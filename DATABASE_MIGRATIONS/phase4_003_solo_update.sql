-- Phase 4 / migration 3: solo upgrade. Replaces the phase 3 solo functions (create or replace, same names).
-- Changes: 15 categories (table), explanation after each answer, XP through the ledger (once per match),
-- achievements check at the end, and the Daily Challenge (kind 'daily': same 5 questions for everybody, once per day, streak + bonus).
begin;

create or replace function public.start_solo(p_category text, p_difficulty text, p_count int)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_ids uuid[]; v_match uuid; v_limit int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_category(p_category) then raise exception 'BAD_CATEGORY'; end if;
  if p_difficulty not in ('easy','medium','hard') then raise exception 'BAD_DIFFICULTY'; end if;
  if p_count is null or p_count not between 3 and 20 then raise exception 'BAD_COUNT'; end if;
  v_limit := case p_difficulty when 'easy' then 20 when 'medium' then 15 else 10 end;
  select array_agg(s.id order by random()) into v_ids from (
    select q.id from public.questions q where q.category = p_category and q.owner is null and q.active
    order by (q.difficulty = p_difficulty) desc, random() limit p_count) s;
  if v_ids is null then raise exception 'NO_QUESTIONS'; end if;
  insert into public.matches (category, kind, ranked, question_ids, question_started_at, difficulty, time_limit)
    values (p_category, 'solo', true, v_ids, null, p_difficulty, v_limit) returning id into v_match;
  insert into public.match_players (match_id, player_id) values (v_match, auth.uid());
  return v_match;
end $$;

create or replace function public.start_daily() returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_day date := (now() at time zone 'utc')::date; v_ids uuid[]; v_match uuid;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if exists (select 1 from public.daily_completions where player_id = auth.uid() and day = v_day) then raise exception 'ALREADY_DONE'; end if;
  select m.id into v_match from public.matches m join public.match_players mp on mp.match_id = m.id
    where m.kind = 'daily' and m.status = 'playing' and mp.player_id = auth.uid() and (m.created_at at time zone 'utc')::date = v_day limit 1;
  if v_match is not null then return v_match; end if;                      -- resume today's unfinished daily
  perform pg_advisory_xact_lock(hashtext('daily-' || v_day::text));
  if not exists (select 1 from public.daily_challenges where day = v_day) then
    select array_agg(s.id) into v_ids from (select q.id from public.questions q where q.owner is null and q.active order by random() limit 5) s;
    if coalesce(cardinality(v_ids), 0) < 5 then raise exception 'NO_QUESTIONS'; end if;
    insert into public.daily_challenges (day, question_ids) values (v_day, v_ids) on conflict do nothing;
  end if;
  select dc.question_ids into v_ids from public.daily_challenges dc where dc.day = v_day;
  insert into public.matches (category, kind, ranked, question_ids, question_started_at, difficulty, time_limit)
    values ('daily', 'daily', true, v_ids, null, 'medium', 15) returning id into v_match;
  insert into public.match_players (match_id, player_id) values (v_match, auth.uid());
  return v_match;
end $$;

create or replace function public.solo_get(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.matches; mp public.match_players; v_qs jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind in ('solo','daily');
  select * into mp from public.match_players where match_id = p_match and player_id = auth.uid();
  if m.id is null or mp.match_id is null then raise exception 'NOT_IN_MATCH'; end if;
  select jsonb_agg(jsonb_build_object('id', q.id, 'body', q.body, 'options', q.options) order by t.ord) into v_qs
    from unnest(m.question_ids) with ordinality as t(qid, ord) join public.questions q on q.id = t.qid;
  return jsonb_build_object('id', m.id, 'kind', m.kind, 'status', m.status, 'category', m.category, 'difficulty', m.difficulty,
    'time_limit', m.time_limit, 'current_index', m.current_index, 'total', cardinality(m.question_ids),
    'score', mp.score, 'correct', mp.correct, 'questions', coalesce(v_qs, '[]'::jsonb),
    'seconds_left', case when m.status <> 'playing' then 0 when m.question_started_at is null then m.time_limit
      else greatest(0, m.time_limit - extract(epoch from (now() - m.question_started_at)))::numeric(6,2) end);
end $$;

create or replace function public.solo_begin(p_match uuid, p_index int) returns numeric
language plpgsql security definer set search_path = '' as $$
declare m public.matches;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind in ('solo','daily') for update;
  if m.id is null or not exists (select 1 from public.match_players where match_id = p_match and player_id = auth.uid()) then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'playing' then raise exception 'MATCH_FINISHED'; end if;
  if p_index <> m.current_index then raise exception 'WRONG_QUESTION'; end if;
  if m.question_started_at is null then
    update public.matches set question_started_at = now() where id = p_match;
    return m.time_limit;
  end if;
  return greatest(0, m.time_limit - extract(epoch from (now() - m.question_started_at)))::numeric(6,2);
end $$;

create or replace function public.solo_answer(p_match uuid, p_index int, p_choice int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m public.matches; q public.questions; v_el numeric; v_late boolean; v_ok boolean; v_pts int := 0; v_base int;
        v_total int; v_correct int; v_score int; v_xp int := 0; v_fin boolean := false; p public.profiles; v_streak int; v_day date;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_choice is not null and p_choice not between 0 and 3 then raise exception 'BAD_CHOICE'; end if;
  select * into m from public.matches where id = p_match and kind in ('solo','daily') for update;
  if m.id is null or not exists (select 1 from public.match_players where match_id = p_match and player_id = auth.uid()) then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'playing' then raise exception 'MATCH_FINISHED'; end if;
  if p_index <> m.current_index then raise exception 'WRONG_QUESTION'; end if;
  if m.question_started_at is null then raise exception 'NOT_STARTED'; end if;
  select * into q from public.questions where id = m.question_ids[p_index + 1];
  v_el := extract(epoch from (now() - m.question_started_at));
  v_late := v_el > m.time_limit + 1.5;
  v_ok := p_choice is not null and not v_late and p_choice = q.correct_index;
  if v_ok then
    v_base := case m.difficulty when 'easy' then 100 when 'medium' then 150 else 200 end;
    v_pts := v_base + round(v_base * 0.5 * (1 - least(v_el, m.time_limit) / m.time_limit))::int;
  end if;
  insert into public.answers (match_id, player_id, question_index, chosen, is_correct, points)
    values (p_match, auth.uid(), p_index, case when v_late then null else p_choice end, v_ok, v_pts);
  update public.match_players mp set score = mp.score + v_pts, correct = mp.correct + (v_ok)::int
    where mp.match_id = p_match and mp.player_id = auth.uid() returning mp.score, mp.correct into v_score, v_correct;
  v_total := cardinality(m.question_ids);
  if p_index + 1 >= v_total then
    v_fin := true;
    v_xp := v_correct * 10 + case when v_total >= 5 and v_correct = v_total then 25 else 0 end;
    update public.matches set status = 'finished', finished_at = now(), question_started_at = null where id = p_match;
    if m.kind = 'daily' then
      v_day := (m.created_at at time zone 'utc')::date;
      select * into p from public.profiles where id = auth.uid() for update;
      v_streak := case when p.last_daily = v_day - 1 then p.streak + 1 when p.last_daily = v_day then p.streak else 1 end;
      update public.profiles set streak = v_streak, last_daily = v_day where id = auth.uid();
      insert into public.daily_completions (player_id, day, score) values (auth.uid(), v_day, v_score) on conflict do nothing;
      v_xp := v_xp + 20 + least(v_streak, 7) * 5;
    end if;
    update public.matches set xp_awarded = v_xp where id = p_match;
    update public.match_players set xp_awarded = v_xp, placement = 1 where match_id = p_match and player_id = auth.uid();
    perform public.grant_xp(auth.uid(), v_xp, 'match', p_match);           -- once per match (unique ledger row)
    perform public.check_achievements(auth.uid());
  else
    update public.matches set current_index = p_index + 1, question_started_at = null where id = p_match;
  end if;
  return jsonb_build_object('is_correct', v_ok, 'timed_out', p_choice is null or v_late, 'points', v_pts, 'correct_index', q.correct_index,
    'explanation', q.explanation, 'score', v_score, 'correct', v_correct, 'finished', v_fin);
end $$;

create or replace function public.solo_result(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.matches; mp public.match_players; p public.profiles; v_total int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind in ('solo','daily');
  select * into mp from public.match_players where match_id = p_match and player_id = auth.uid();
  if m.id is null or mp.match_id is null then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'finished' then raise exception 'NOT_FINISHED'; end if;
  select * into p from public.profiles where id = auth.uid();
  v_total := cardinality(m.question_ids);
  return jsonb_build_object('kind', m.kind, 'category', m.category, 'difficulty', m.difficulty, 'score', mp.score, 'correct', mp.correct,
    'wrong', v_total - mp.correct, 'total', v_total, 'percent', round(100.0 * mp.correct / v_total),
    'seconds', round(extract(epoch from (m.finished_at - m.created_at))), 'xp_awarded', coalesce(m.xp_awarded, 0),
    'xp_total', p.xp, 'level', p.level, 'xp_in_level', p.xp % 500, 'xp_per_level', 500, 'streak', p.streak);
end $$;

create or replace function public.report_question(p_question uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.questions where id = p_question and owner is null) then raise exception 'NOT_FOUND'; end if;
  insert into public.question_reports (question, reporter, reason) values (p_question, auth.uid(), left(btrim(p_reason), 300))
    on conflict (question, reporter) do nothing;
end $$;

revoke all on function public.start_solo(text, text, int), public.start_daily(), public.solo_get(uuid), public.solo_begin(uuid, int),
  public.solo_answer(uuid, int, int), public.solo_result(uuid), public.report_question(uuid, text) from public, anon;
grant execute on function public.start_solo(text, text, int), public.start_daily(), public.solo_get(uuid), public.solo_begin(uuid, int),
  public.solo_answer(uuid, int, int), public.solo_result(uuid), public.report_question(uuid, text) to authenticated;
commit;
