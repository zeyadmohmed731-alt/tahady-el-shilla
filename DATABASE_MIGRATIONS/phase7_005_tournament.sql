-- phase7_005: light tournament (3 rounds back to back in one match, running total, per-round points)
alter table public.rooms add column if not exists rounds int not null default 1 check (rounds in (1, 3));
alter table public.matches add column if not exists rounds int not null default 1;
drop function if exists public.create_room_v2(text, uuid, text, text, int, text, int);
CREATE OR REPLACE FUNCTION public.create_room_v2(p_category text, p_quiz uuid DEFAULT NULL::uuid, p_name text DEFAULT NULL::text, p_mode text DEFAULT 'classic'::text, p_count integer DEFAULT 10, p_difficulty text DEFAULT 'mixed'::text, p_time integer DEFAULT 15, p_rounds integer DEFAULT 1)
 RETURNS TABLE(room_id uuid, code text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_code text; v_id uuid; v_cat text := p_category; v_name text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_mode not in ('classic','speed','survival') then raise exception 'BAD_MODE'; end if;
  if p_rounds not in (1, 3) then raise exception 'BAD_ROUNDS'; end if;
  if p_rounds = 3 and (p_mode = 'survival' or p_quiz is not null) then raise exception 'BAD_ROUNDS'; end if;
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
  insert into public.rooms (code, host, category, quiz_id, name, mode, question_count, difficulty, time_limit, rounds)
    values (v_code, auth.uid(), v_cat, p_quiz, v_name, p_mode, p_count, p_difficulty, p_time, p_rounds) returning id into v_id;
  insert into public.room_players (room_id, player_id) values (v_id, auth.uid());
  return query select v_id, v_code;
end $function$;
CREATE OR REPLACE FUNCTION public.start_match(p_room uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.rooms; v_ids uuid[]; v_match uuid; v_n int; v_u record; v_t1 int; v_t2 int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into r from public.rooms where id = p_room for update;
  if not found or r.host <> auth.uid() then raise exception 'NOT_HOST'; end if;
  if r.status <> 'lobby' then raise exception 'ALREADY_STARTED'; end if;
  select count(*) into v_n from public.room_players where room_id = p_room;
  if v_n < 2 then raise exception 'NEED_PLAYERS'; end if;
  if r.teams then
    for v_u in select rp.player_id from public.room_players rp where rp.room_id = p_room and rp.team is null order by rp.joined_at loop
      select count(*) filter (where team = 1), count(*) filter (where team = 2) into v_t1, v_t2 from public.room_players where room_id = p_room;
      update public.room_players set team = case when v_t1 <= v_t2 then 1 else 2 end where room_id = p_room and player_id = v_u.player_id;
    end loop;
    select count(*) filter (where team = 1), count(*) filter (where team = 2) into v_t1, v_t2 from public.room_players where room_id = p_room;
    if v_t1 = 0 or v_t2 = 0 then raise exception 'NEED_TEAMS'; end if;
  end if;
  if r.quiz_id is not null then
    select array_agg(s.id order by s.pos) into v_ids from (
      select qq.question_id as id, qq.position as pos from public.quiz_questions qq join public.quizzes z on z.id = qq.quiz_id
      where qq.quiz_id = r.quiz_id and (z.is_public or z.owner = r.host) order by qq.position limit r.question_count) s;
  else
    select array_agg(s.id order by random()) into v_ids from (
      select q.id from public.questions q where q.category = r.category and q.owner is null and q.active
      order by case when r.difficulty = 'mixed' then 0 when q.difficulty = r.difficulty then 0 else 1 end, random() limit r.question_count * r.rounds) s;
    if v_ids is not null and cardinality(v_ids) < r.question_count * r.rounds then raise exception 'NOT_ENOUGH_QUESTIONS'; end if;
  end if;
  if v_ids is null then raise exception 'NO_QUESTIONS'; end if;
  insert into public.matches (room_id, category, kind, ranked, question_ids, current_index, phase, phase_started_at, question_started_at,
                              difficulty, time_limit, mode, teams, rounds)
    values (p_room, r.category, 'room', r.quiz_id is null, v_ids, 0, 'question', now() + interval '5 seconds', now() + interval '5 seconds',
            case when r.difficulty = 'mixed' then null else r.difficulty end, r.time_limit, r.mode, r.teams, r.rounds) returning id into v_match;
  insert into public.match_players (match_id, player_id, team) select v_match, rp.player_id, rp.team from public.room_players rp where rp.room_id = p_room;
  update public.rooms set status = 'starting', match_id = v_match where id = p_room;
  for v_u in select rp.player_id from public.room_players rp where rp.room_id = p_room and rp.player_id <> auth.uid() loop
    perform public.notify(v_u.player_id, 'match_start', jsonb_build_object('room_id', p_room, 'name', r.name));
  end loop;
  return v_match;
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
  elsif m.phase = 'reveal' and now() >= m.phase_started_at + (case when m.rounds > 1 and m.current_index + 1 < cardinality(m.question_ids) and (m.current_index + 1) % (cardinality(m.question_ids) / m.rounds) = 0 then interval '8 seconds' else interval '4 seconds' end) then
    if m.current_index + 1 >= cardinality(m.question_ids)
       or (m.mode = 'survival' and (select count(*) from public.match_players where match_id = p_match and elim_index is null) <= 1) then
      perform public._mp_finish(p_match);
    else
      update public.matches set current_index = m.current_index + 1, phase = 'question', phase_started_at = now() where id = p_match;
    end if;
  end if;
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
    'question', v_q, 'my_choice', v_mine, 'reveal', v_rev, 'xp_total_awarded', m.xp_awarded, 'teams', m.teams, 'rounds', m.rounds, 'round_size', cardinality(m.question_ids) / m.rounds,
    'round_pts', case when m.rounds > 1 then (select coalesce(jsonb_object_agg(z.pid, z.o), '{}'::jsonb) from (
        select y.player_id as pid, jsonb_object_agg((y.rn + 1)::text, y.sp) as o from (
          select a.player_id, a.question_index / (cardinality(m.question_ids) / m.rounds) as rn, sum(a.points)::int as sp
          from public.answers a where a.match_id = p_match group by 1, 2) y group by y.player_id) z) else null end,
    'my_prediction', (select pr.predicted from public.room_predictions pr where pr.room_id = m.room_id and pr.player_id = auth.uid()),
    'prediction_hit', case when m.status = 'finished' then exists (select 1 from public.room_predictions pr join public.match_players w on w.match_id = p_match and w.player_id = pr.predicted and w.placement = 1
                                                                 where pr.room_id = m.room_id and pr.player_id = auth.uid()) else null end,
    'team_scores', (select jsonb_build_object('1', coalesce(sum(score) filter (where team = 1), 0), '2', coalesce(sum(score) filter (where team = 2), 0)) from public.match_players where match_id = p_match));
end $function$;
CREATE OR REPLACE FUNCTION public.rematch(p_match uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.matches; o public.rooms; r public.rooms; v_code text; v_id uuid; v_me text; v_u record;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind = 'room' for update;   -- the lock makes two quick taps share one room
  if not found or not public.is_match_member(p_match) then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'finished' then raise exception 'MATCH_NOT_FINISHED'; end if;
  select * into o from public.rooms where id = m.room_id;
  if exists (select 1 from public.room_bans where room_id = o.id and player_id = auth.uid()) then raise exception 'REMOVED_FROM_ROOM'; end if;
  select * into r from public.rooms where rematch_of = p_match and status = 'lobby';
  if found then
    if not exists (select 1 from public.room_players where room_id = r.id and player_id = auth.uid()) then
      if (select count(*) from public.room_players where room_id = r.id) >= 8 then raise exception 'ROOM_FULL'; end if;
      insert into public.room_players (room_id, player_id) values (r.id, auth.uid()) on conflict do nothing;
    end if;
    return r.id;
  end if;
  if (select count(*) from public.rooms x where x.host = auth.uid() and x.status in ('lobby','starting','playing')) >= 3 then raise exception 'TOO_MANY_ROOMS'; end if;
  loop
    v_code := lpad((100000 + floor(random() * 900000))::int::text, 6, '0');
    exit when not exists (select 1 from public.rooms x where x.code = v_code);
  end loop;
  insert into public.rooms (code, host, category, quiz_id, name, mode, question_count, difficulty, time_limit, rounds, rematch_of)
    values (v_code, auth.uid(), o.category, o.quiz_id, o.name, o.mode, o.question_count, o.difficulty, o.time_limit, o.rounds, p_match) returning id into v_id;
  insert into public.room_players (room_id, player_id) values (v_id, auth.uid());
  select username into v_me from public.profiles where id = auth.uid();
  for v_u in select mp.player_id from public.match_players mp where mp.match_id = p_match and mp.player_id <> auth.uid()
             and not exists (select 1 from public.room_bans b where b.room_id = o.id and b.player_id = mp.player_id) loop
    perform public.notify(v_u.player_id, 'room_invite', jsonb_build_object('room_id', v_id, 'code', v_code, 'name', o.name, 'from', v_me));
  end loop;
  return v_id;
end $function$;

revoke all on function public.create_room_v2(text, uuid, text, text, int, text, int, int), public.start_match(uuid), public.mp_get(uuid), public.rematch(uuid) from public, anon;
grant execute on function public.create_room_v2(text, uuid, text, text, int, text, int, int), public.start_match(uuid), public.mp_get(uuid), public.rematch(uuid) to authenticated;
revoke all on function public._mp_advance(uuid) from public, anon, authenticated;
