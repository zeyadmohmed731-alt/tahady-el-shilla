-- phase7_002: survival mode (wrong or missing answer = out; last player standing wins)
alter table public.rooms drop constraint if exists rooms_mode_check;
alter table public.rooms add constraint rooms_mode_check check (mode in ('classic', 'speed', 'survival'));
alter table public.match_players add column if not exists elim_index int;
CREATE OR REPLACE FUNCTION public.create_room_v2(p_category text, p_quiz uuid DEFAULT NULL::uuid, p_name text DEFAULT NULL::text, p_mode text DEFAULT 'classic'::text, p_count integer DEFAULT 10, p_difficulty text DEFAULT 'mixed'::text, p_time integer DEFAULT 15)
 RETURNS TABLE(room_id uuid, code text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_code text; v_id uuid; v_cat text := p_category; v_name text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_mode not in ('classic','speed','survival') then raise exception 'BAD_MODE'; end if;
  if p_count not between 10 and 30 then raise exception 'BAD_COUNT'; end if;
  if p_difficulty not in ('mixed','easy','medium','hard') then raise exception 'BAD_DIFFICULTY'; end if;
  if p_time not between 5 and 60 then raise exception 'BAD_TIME'; end if;
  if p_quiz is null then
    if not public.is_category(v_cat) then raise exception 'BAD_CATEGORY'; end if;
  else
    if not exists (select 1 from public.quizzes z where z.id = p_quiz and (z.is_public or z.owner = auth.uid())) then raise exception 'QUIZ_NOT_ALLOWED'; end if;
    v_cat := 'custom';
  end if;
  v_name := nullif(btrim(coalesce(p_name, '')), '');
  if v_name is null then select 'غرفة ' || p.username into v_name from public.profiles p where p.id = auth.uid(); end if;
  v_name := left(v_name, 40);
  -- at most 3 open rooms per host (stops spam)
  if (select count(*) from public.rooms r where r.host = auth.uid() and r.status in ('lobby','starting','playing')) >= 3 then raise exception 'TOO_MANY_ROOMS'; end if;
  loop
    v_code := lpad((100000 + floor(random() * 900000))::int::text, 6, '0');
    exit when not exists (select 1 from public.rooms r where r.code = v_code);
  end loop;
  insert into public.rooms (code, host, category, quiz_id, name, mode, question_count, difficulty, time_limit)
    values (v_code, auth.uid(), v_cat, p_quiz, v_name, p_mode, p_count, p_difficulty, p_time) returning id into v_id;
  insert into public.room_players (room_id, player_id) values (v_id, auth.uid());
  return query select v_id, v_code;
end $function$;
CREATE OR REPLACE FUNCTION public.mp_answer(p_match uuid, p_index integer, p_choice integer, p_wager integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.matches; q public.questions; v_el numeric; v_ok boolean; v_pts int := 0; v_base int; v_bonus int; v_delta int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_choice not between 0 and 3 then raise exception 'BAD_CHOICE'; end if;
  if p_wager is null or p_wager not between 0 and 10 then raise exception 'BAD_WAGER'; end if;
  select * into m from public.matches where id = p_match and kind = 'room' for update;
  if not found or not public.is_match_member(p_match) then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'playing' then raise exception 'MATCH_FINISHED'; end if;
  if m.mode = 'survival' and exists (select 1 from public.match_players where match_id = p_match and player_id = auth.uid() and elim_index is not null) then raise exception 'ELIMINATED'; end if;
  if m.phase <> 'question' or p_index <> m.current_index then raise exception 'WRONG_QUESTION'; end if;
  if now() < m.phase_started_at then raise exception 'NOT_STARTED'; end if;
  v_el := extract(epoch from (now() - m.phase_started_at));
  if v_el > m.time_limit + 1 then raise exception 'TOO_LATE'; end if;
  if exists (select 1 from public.answers a where a.match_id = p_match and a.player_id = auth.uid() and a.question_index = p_index) then raise exception 'ALREADY_ANSWERED'; end if;
  select * into q from public.questions where id = m.question_ids[p_index + 1];
  v_ok := p_choice = q.correct_index and v_el <= m.time_limit + 1;
  if v_ok then
    if m.mode = 'speed' then v_base := 50; v_bonus := 150; else v_base := 100; v_bonus := 50; end if;
    v_pts := v_base + round(v_bonus * (1 - least(v_el, m.time_limit) / m.time_limit))::int + p_wager;   -- right: normal points + the stake
  else
    v_pts := -p_wager;                                                                                   -- wrong: lose the stake
  end if;
  insert into public.answers (match_id, player_id, question_index, chosen, is_correct, points, wager) values (p_match, auth.uid(), p_index, p_choice, v_ok, v_pts, p_wager);
  update public.match_players mp set score = greatest(0, mp.score + v_pts), correct = mp.correct + (v_ok)::int, answered_index = p_index
    where mp.match_id = p_match and mp.player_id = auth.uid();                                           -- score never goes below 0
  perform public._mp_advance(p_match);
  return jsonb_build_object('accepted', true);
end $function$;
CREATE OR REPLACE FUNCTION public._mp_advance(p_match uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.matches; v_answered int; v_members int; r public.rooms;
begin
  select * into m from public.matches where id = p_match and kind = 'room' for update;
  if not found or m.status <> 'playing' then return; end if;
  if now() < m.phase_started_at then return; end if;                       -- still counting down
  update public.rooms set status = 'playing' where id = m.room_id and status = 'starting';
  if m.phase = 'question' then
    select count(*) into v_answered from public.answers a join public.match_players mp on mp.match_id = a.match_id and mp.player_id = a.player_id
      where a.match_id = p_match and a.question_index = m.current_index and (m.mode <> 'survival' or mp.elim_index is null);
    select count(*) into v_members from public.match_players mp where mp.match_id = p_match and (m.mode <> 'survival' or mp.elim_index is null);
    if v_answered >= v_members or now() >= m.phase_started_at + make_interval(secs => m.time_limit + 1) then
      if m.mode = 'survival' then   -- alive players who missed or answered wrong are out; if nobody got it right, nobody is out
        update public.match_players mp set elim_index = m.current_index
          where mp.match_id = p_match and mp.elim_index is null
            and not exists (select 1 from public.answers a where a.match_id = p_match and a.player_id = mp.player_id and a.question_index = m.current_index and a.is_correct)
            and exists (select 1 from public.answers a2 join public.match_players x on x.match_id = a2.match_id and x.player_id = a2.player_id
                        where a2.match_id = p_match and a2.question_index = m.current_index and a2.is_correct and x.elim_index is null);
      end if;
      update public.matches set phase = 'reveal', phase_started_at = now() where id = p_match;
    end if;
  elsif m.phase = 'reveal' and now() >= m.phase_started_at + interval '4 seconds' then
    if m.current_index + 1 >= cardinality(m.question_ids)
       or (m.mode = 'survival' and (select count(*) from public.match_players where match_id = p_match and elim_index is null) <= 1) then
      perform public._mp_finish(p_match);
    else
      update public.matches set current_index = m.current_index + 1, phase = 'question', phase_started_at = now() where id = p_match;
    end if;
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public._mp_finish(p_match uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.matches; v_xp int; v_n int; v_u record;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status = 'finished' then return; end if;                           -- finish (and XP) happens exactly once
  select count(*) into v_n from public.match_players where match_id = p_match;
  update public.match_players mp set placement = s.pl from (
    select x.player_id, case when m.teams then dense_rank() over (order by x.tscore desc)
                             when m.mode = 'survival' then rank() over (order by coalesce(x.elim, 1000000) desc, x.score desc)
                             else rank() over (order by x.score desc, x.correct desc) end as pl
    from (select player_id, score, correct, elim_index as elim, sum(score) over (partition by team) as tscore from public.match_players where match_id = p_match) x) s
    where mp.match_id = p_match and mp.player_id = s.player_id;
  update public.matches set status = 'finished', finished_at = now() where id = p_match;
  update public.rooms set status = 'finished' where id = m.room_id;
  for v_u in select mp.player_id, mp.placement, mp.correct from public.match_players mp where mp.match_id = p_match loop
    v_xp := 0;
    if m.ranked then   -- unranked (custom quiz) matches never give XP or count for the league
      v_xp := v_u.correct * 10 + case when m.teams then (case when v_u.placement = 1 then 30 else 0 end) when v_n >= 2 and v_u.placement = 1 then 30 when v_n >= 2 and v_u.placement = 2 then 20 when v_n >= 2 and v_u.placement = 3 then 10 else 0 end;
      perform public.grant_xp(v_u.player_id, v_xp, 'match', p_match);
    end if;
    update public.match_players set xp_awarded = v_xp where match_id = p_match and player_id = v_u.player_id;
    if v_u.placement = 1 and v_n >= 2 then perform public.notify(v_u.player_id, 'win', jsonb_build_object('match_id', p_match)); end if;
    perform public.check_achievements(v_u.player_id);
  end loop;
  update public.matches set xp_awarded = (select coalesce(max(xp_awarded), 0) from public.match_players where match_id = p_match) where id = p_match;
end $function$;
CREATE OR REPLACE FUNCTION public.mp_get(p_match uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.matches; q public.questions; v_players jsonb; v_q jsonb := null; v_rev jsonb := null; v_mine int; v_started boolean;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind = 'room';
  if not found or not public.is_match_member(p_match) then raise exception 'NOT_IN_MATCH'; end if;
  v_started := now() >= m.phase_started_at or m.current_index > 0;
  select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'avatar', p.avatar, 'level', p.level, 'score', mp.score, 'correct', mp.correct,
      'answered', mp.answered_index >= m.current_index and m.status = 'playing', 'placement', mp.placement, 'team', mp.team, 'alive', mp.elim_index is null, 'xp', mp.xp_awarded,
      'present', exists (select 1 from public.room_players rp where rp.room_id = m.room_id and rp.player_id = mp.player_id)) order by mp.score desc, p.username)
    into v_players from public.match_players mp join public.profiles p on p.id = mp.player_id where mp.match_id = p_match;
  if m.status = 'playing' and v_started then
    select * into q from public.questions where id = m.question_ids[m.current_index + 1];
    v_q := jsonb_build_object('id', q.id, 'body', q.body, 'options', q.options);
    select a.chosen into v_mine from public.answers a where a.match_id = p_match and a.player_id = auth.uid() and a.question_index = m.current_index;
    if m.phase = 'reveal' then
      v_rev := jsonb_build_object('correct_index', q.correct_index, 'explanation', q.explanation,
        'answers', coalesce((select jsonb_agg(jsonb_build_object('player', a.player_id, 'chosen', a.chosen, 'is_correct', a.is_correct, 'points', a.points))
                             from public.answers a where a.match_id = p_match and a.question_index = m.current_index), '[]'::jsonb));
    end if;
  end if;
  return jsonb_build_object('id', m.id, 'room_id', m.room_id, 'status', m.status, 'phase', m.phase, 'current_index', m.current_index,
    'total', cardinality(m.question_ids), 'time_limit', m.time_limit, 'mode', m.mode, 'ranked', m.ranked, 'category', m.category,
    'phase_started_at', m.phase_started_at, 'server_now', now(), 'players', coalesce(v_players, '[]'::jsonb),
    'question', v_q, 'my_choice', v_mine, 'reveal', v_rev, 'xp_total_awarded', m.xp_awarded, 'teams', m.teams,
    'team_scores', (select jsonb_build_object('1', coalesce(sum(score) filter (where team = 1), 0), '2', coalesce(sum(score) filter (where team = 2), 0)) from public.match_players where match_id = p_match));
end $function$;
CREATE OR REPLACE FUNCTION public.set_room_teams(p_room uuid, p_on boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_u record; v_t1 int := 0; v_t2 int := 0;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.rooms where id = p_room and host = auth.uid() and status = 'lobby') then raise exception 'NOT_HOST'; end if;
  if p_on and exists (select 1 from public.rooms where id = p_room and mode = 'survival') then raise exception 'NOT_WITH_SURVIVAL'; end if;
  update public.rooms set teams = coalesce(p_on, false) where id = p_room;
  if p_on then
    for v_u in select player_id from public.room_players where room_id = p_room order by joined_at loop
      if v_t1 <= v_t2 then update public.room_players set team = 1 where room_id = p_room and player_id = v_u.player_id; v_t1 := v_t1 + 1;
      else update public.room_players set team = 2 where room_id = p_room and player_id = v_u.player_id; v_t2 := v_t2 + 1; end if;
    end loop;
  else update public.room_players set team = null where room_id = p_room; end if;
end $function$;

revoke all on function public.create_room_v2(text, uuid, text, text, int, text, int), public.mp_answer(uuid, int, int, int), public.mp_get(uuid), public.set_room_teams(uuid, boolean) from public, anon;
grant execute on function public.create_room_v2(text, uuid, text, text, int, text, int), public.mp_answer(uuid, int, int, int), public.mp_get(uuid), public.set_room_teams(uuid, boolean) to authenticated;
revoke all on function public._mp_advance(uuid), public._mp_finish(uuid) from public, anon, authenticated;
