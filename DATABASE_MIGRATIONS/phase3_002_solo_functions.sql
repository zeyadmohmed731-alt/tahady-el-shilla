-- Phase 3 / migration 2: server-side solo game. Run after phase3_001. Idempotent (create or replace).
-- Everything that matters (question choice, timing, scoring, XP) is computed here, never in the browser.
-- XP rule : 10 XP per correct answer + 25 XP bonus for a perfect match of 5+ questions.
-- Score   : base (easy 100 / medium 150 / hard 200) + speed bonus up to 50% of base (linear over the time limit).
-- Timer   : easy 20s / medium 15s / hard 10s per question, started on the server by solo_begin (+1.5s network grace).
begin;

create or replace function public.start_solo(p_category text, p_difficulty text, p_count int)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_ids uuid[]; v_match uuid; v_limit int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_category not in ('football','general','funny','science','history') then raise exception 'BAD_CATEGORY'; end if;
  if p_difficulty not in ('easy','medium','hard') then raise exception 'BAD_DIFFICULTY'; end if;
  if p_count is null or p_count not between 3 and 20 then raise exception 'BAD_COUNT'; end if;
  v_limit := case p_difficulty when 'easy' then 20 when 'medium' then 15 else 10 end;
  -- chosen difficulty first, then the rest of the category; built-in bank only; shuffled; no repeats (distinct rows)
  select array_agg(s.id order by random()) into v_ids from (
    select q.id from public.questions q
    where q.category = p_category and q.owner is null
    order by (q.difficulty = p_difficulty) desc, random()
    limit p_count) s;
  if v_ids is null then raise exception 'NO_QUESTIONS'; end if;
  insert into public.matches (category, kind, ranked, question_ids, question_started_at, difficulty, time_limit)
    values (p_category, 'solo', true, v_ids, null, p_difficulty, v_limit) returning id into v_match;
  insert into public.match_players (match_id, player_id) values (v_match, auth.uid());
  return v_match;
end $$;

-- Read the match state. Never returns correct_index.
create or replace function public.solo_get(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.matches; mp public.match_players; v_qs jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind = 'solo';
  select * into mp from public.match_players where match_id = p_match and player_id = auth.uid();
  if m.id is null or mp.match_id is null then raise exception 'NOT_IN_MATCH'; end if;
  select jsonb_agg(jsonb_build_object('id', q.id, 'body', q.body, 'options', q.options) order by t.ord) into v_qs
    from unnest(m.question_ids) with ordinality as t(qid, ord) join public.questions q on q.id = t.qid;
  return jsonb_build_object('id', m.id, 'status', m.status, 'category', m.category, 'difficulty', m.difficulty,
    'time_limit', m.time_limit, 'current_index', m.current_index, 'total', cardinality(m.question_ids),
    'score', mp.score, 'correct', mp.correct, 'questions', coalesce(v_qs, '[]'::jsonb),
    'seconds_left', case when m.status <> 'playing' then 0 when m.question_started_at is null then m.time_limit
      else greatest(0, m.time_limit - extract(epoch from (now() - m.question_started_at)))::numeric(6,2) end);
end $$;

-- Starts the clock of the current question on the server (idempotent: a reload does not restart it).
create or replace function public.solo_begin(p_match uuid, p_index int) returns numeric
language plpgsql security definer set search_path = '' as $$
declare m public.matches;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind = 'solo' for update;
  if m.id is null or not exists (select 1 from public.match_players where match_id = p_match and player_id = auth.uid())
    then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'playing' then raise exception 'MATCH_FINISHED'; end if;
  if p_index <> m.current_index then raise exception 'WRONG_QUESTION'; end if;
  if m.question_started_at is null then
    update public.matches set question_started_at = now() where id = p_match;
    return m.time_limit;
  end if;
  return greatest(0, m.time_limit - extract(epoch from (now() - m.question_started_at)))::numeric(6,2);
end $$;

-- Answer (p_choice NULL = time ran out). The match row is locked, so the answer is accepted once,
-- XP is granted once (only by the playing -> finished transition) and nobody can answer for someone else.
create or replace function public.solo_answer(p_match uuid, p_index int, p_choice int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m public.matches; q public.questions; v_el numeric; v_late boolean; v_ok boolean; v_pts int := 0; v_base int;
        v_total int; v_correct int; v_score int; v_xp int := 0; v_fin boolean := false;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_choice is not null and p_choice not between 0 and 3 then raise exception 'BAD_CHOICE'; end if;
  select * into m from public.matches where id = p_match and kind = 'solo' for update;
  if m.id is null or not exists (select 1 from public.match_players where match_id = p_match and player_id = auth.uid())
    then raise exception 'NOT_IN_MATCH'; end if;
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
    update public.matches set status = 'finished', finished_at = now(), question_started_at = null, xp_awarded = v_xp where id = p_match;
    if m.ranked and v_xp > 0 then update public.profiles set xp = xp + v_xp where id = auth.uid(); end if;
  else
    update public.matches set current_index = p_index + 1, question_started_at = null where id = p_match;
  end if;
  return jsonb_build_object('is_correct', v_ok, 'timed_out', p_choice is null or v_late, 'points', v_pts,
    'correct_index', q.correct_index, 'score', v_score, 'correct', v_correct, 'finished', v_fin);
end $$;

create or replace function public.solo_result(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.matches; mp public.match_players; p public.profiles; v_total int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind = 'solo';
  select * into mp from public.match_players where match_id = p_match and player_id = auth.uid();
  if m.id is null or mp.match_id is null then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'finished' then raise exception 'NOT_FINISHED'; end if;
  select * into p from public.profiles where id = auth.uid();
  v_total := cardinality(m.question_ids);
  return jsonb_build_object('category', m.category, 'difficulty', m.difficulty, 'score', mp.score, 'correct', mp.correct,
    'wrong', v_total - mp.correct, 'total', v_total, 'percent', round(100.0 * mp.correct / v_total),
    'seconds', round(extract(epoch from (m.finished_at - m.created_at))), 'xp_awarded', coalesce(m.xp_awarded, 0),
    'xp_total', p.xp, 'level', p.level, 'xp_in_level', p.xp % 500, 'xp_per_level', 500);
end $$;

revoke all on function public.start_solo(text, text, int), public.solo_get(uuid), public.solo_begin(uuid, int),
  public.solo_answer(uuid, int, int), public.solo_result(uuid) from public, anon;
grant execute on function public.start_solo(text, text, int), public.solo_get(uuid), public.solo_begin(uuid, int),
  public.solo_answer(uuid, int, int), public.solo_result(uuid) to authenticated;
commit;
