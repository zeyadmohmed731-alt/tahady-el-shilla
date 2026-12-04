-- Phase 4 / migration 2: online rooms + server-driven multiplayer matches. Idempotent (create or replace).
-- Server owns everything: question order, clock, answers, scoring, winner, XP. Clients only call these functions
-- and listen to row changes (Realtime) on rooms / room_players / matches / match_players.
-- Phases of a match: 'question' (phase_started_at may be in the future = countdown) -> 'reveal' (4s) -> next question or finished.
begin;

create or replace function public.create_room_v2(p_category text, p_quiz uuid default null, p_name text default null,
  p_mode text default 'classic', p_count int default 10, p_difficulty text default 'mixed', p_time int default 15)
returns table(room_id uuid, code text) language plpgsql security definer set search_path = '' as $$
declare v_code text; v_id uuid; v_cat text := p_category; v_name text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_mode not in ('classic','speed') then raise exception 'BAD_MODE'; end if;
  if p_count not between 3 and 20 then raise exception 'BAD_COUNT'; end if;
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
end $$;

create or replace function public.join_room(p_code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.rooms;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_code !~ '^[0-9]{6}$' then raise exception 'BAD_CODE'; end if;
  select * into r from public.rooms where code = p_code for update;
  if not found or r.status = 'finished' then raise exception 'ROOM_NOT_FOUND'; end if;
  if public.is_room_member(r.id) then return r.id; end if;          -- already inside: just come back (reconnect)
  if r.status <> 'lobby' then raise exception 'ROOM_STARTED'; end if;
  if (select count(*) from public.room_players where room_id = r.id) >= 8 then raise exception 'ROOM_FULL'; end if;
  insert into public.room_players (room_id, player_id) values (r.id, auth.uid()) on conflict do nothing;
  return r.id;
end $$;

create or replace function public.leave_room(p_room uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms; v_next uuid;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into r from public.rooms where id = p_room for update;
  if not found or not public.is_room_member(p_room) then return; end if;
  delete from public.room_players where room_id = p_room and player_id = auth.uid();
  if r.status = 'lobby' then
    select rp.player_id into v_next from public.room_players rp where rp.room_id = p_room order by rp.joined_at, rp.player_id limit 1;
    if v_next is null then delete from public.rooms where id = p_room;
    elsif r.host = auth.uid() then update public.rooms set host = v_next where id = p_room; end if;
  elsif r.status in ('starting','playing') then
    if not exists (select 1 from public.room_players where room_id = p_room) then
      update public.rooms set status = 'finished' where id = p_room;
      update public.matches set status = 'finished', finished_at = now(), xp_awarded = 0 where id = r.match_id and status <> 'finished';
    end if;
  end if;
end $$;

create or replace function public.start_match(p_room uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.rooms; v_ids uuid[]; v_match uuid; v_n int; v_u record;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into r from public.rooms where id = p_room for update;
  if not found or r.host <> auth.uid() then raise exception 'NOT_HOST'; end if;
  if r.status <> 'lobby' then raise exception 'ALREADY_STARTED'; end if;
  select count(*) into v_n from public.room_players where room_id = p_room;
  if v_n < 2 then raise exception 'NEED_PLAYERS'; end if;
  if r.quiz_id is not null then
    select array_agg(s.id order by s.pos) into v_ids from (
      select qq.question_id as id, qq.position as pos from public.quiz_questions qq join public.quizzes z on z.id = qq.quiz_id
      where qq.quiz_id = r.quiz_id and (z.is_public or z.owner = r.host) order by qq.position limit r.question_count) s;
  else
    select array_agg(s.id order by random()) into v_ids from (
      select q.id from public.questions q where q.category = r.category and q.owner is null and q.active
      order by case when r.difficulty = 'mixed' then 0 when q.difficulty = r.difficulty then 0 else 1 end, random() limit r.question_count) s;
  end if;
  if v_ids is null then raise exception 'NO_QUESTIONS'; end if;
  insert into public.matches (room_id, category, kind, ranked, question_ids, current_index, phase, phase_started_at, question_started_at,
                              difficulty, time_limit, mode)
    values (p_room, r.category, 'room', r.quiz_id is null, v_ids, 0, 'question', now() + interval '5 seconds', now() + interval '5 seconds',
            case when r.difficulty = 'mixed' then null else r.difficulty end, r.time_limit, r.mode) returning id into v_match;
  insert into public.match_players (match_id, player_id) select v_match, rp.player_id from public.room_players rp where rp.room_id = p_room;
  update public.rooms set status = 'starting', match_id = v_match where id = p_room;
  for v_u in select rp.player_id from public.room_players rp where rp.room_id = p_room and rp.player_id <> auth.uid() loop
    perform public.notify(v_u.player_id, 'match_start', jsonb_build_object('room_id', p_room, 'name', r.name));
  end loop;
  return v_match;
end $$;

-- ---- internal: close the question / move on. Idempotent, safe to call from every client every second. ----
create or replace function public._mp_advance(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_answered int; v_members int; r public.rooms;
begin
  select * into m from public.matches where id = p_match and kind = 'room' for update;
  if not found or m.status <> 'playing' then return; end if;
  if now() < m.phase_started_at then return; end if;                       -- still counting down
  update public.rooms set status = 'playing' where id = m.room_id and status = 'starting';
  if m.phase = 'question' then
    select count(*) into v_answered from public.answers a where a.match_id = p_match and a.question_index = m.current_index;
    select count(*) into v_members from public.match_players mp where mp.match_id = p_match;
    if v_answered >= v_members or now() >= m.phase_started_at + make_interval(secs => m.time_limit + 1) then
      update public.matches set phase = 'reveal', phase_started_at = now() where id = p_match;
    end if;
  elsif m.phase = 'reveal' and now() >= m.phase_started_at + interval '4 seconds' then
    if m.current_index + 1 >= cardinality(m.question_ids) then
      perform public._mp_finish(p_match);
    else
      update public.matches set current_index = m.current_index + 1, phase = 'question', phase_started_at = now() where id = p_match;
    end if;
  end if;
end $$;

create or replace function public._mp_finish(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.matches; v_xp int; v_n int; v_u record;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status = 'finished' then return; end if;                           -- finish (and XP) happens exactly once
  select count(*) into v_n from public.match_players where match_id = p_match;
  update public.match_players mp set placement = s.pl from (
    select player_id, rank() over (order by score desc, correct desc) as pl from public.match_players where match_id = p_match) s
    where mp.match_id = p_match and mp.player_id = s.player_id;
  update public.matches set status = 'finished', finished_at = now() where id = p_match;
  update public.rooms set status = 'finished' where id = m.room_id;
  for v_u in select mp.player_id, mp.placement, mp.correct from public.match_players mp where mp.match_id = p_match loop
    v_xp := 0;
    if m.ranked then   -- unranked (custom quiz) matches never give XP or count for the league
      v_xp := v_u.correct * 10 + case when v_n >= 2 and v_u.placement = 1 then 30 when v_n >= 2 and v_u.placement = 2 then 20 when v_n >= 2 and v_u.placement = 3 then 10 else 0 end;
      perform public.grant_xp(v_u.player_id, v_xp, 'match', p_match);
    end if;
    update public.match_players set xp_awarded = v_xp where match_id = p_match and player_id = v_u.player_id;
    if v_u.placement = 1 and v_n >= 2 then perform public.notify(v_u.player_id, 'win', jsonb_build_object('match_id', p_match)); end if;
    perform public.check_achievements(v_u.player_id);
  end loop;
  update public.matches set xp_awarded = (select coalesce(max(xp_awarded), 0) from public.match_players where match_id = p_match) where id = p_match;
end $$;
revoke all on function public._mp_advance(uuid), public._mp_finish(uuid) from public, anon, authenticated;

create or replace function public.mp_tick(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_match_member(p_match) then raise exception 'NOT_IN_MATCH'; end if;
  perform public._mp_advance(p_match);
end $$;

create or replace function public.mp_answer(p_match uuid, p_index int, p_choice int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m public.matches; q public.questions; v_el numeric; v_ok boolean; v_pts int := 0; v_base int; v_bonus int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_choice not between 0 and 3 then raise exception 'BAD_CHOICE'; end if;
  select * into m from public.matches where id = p_match and kind = 'room' for update;
  if not found or not public.is_match_member(p_match) then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'playing' then raise exception 'MATCH_FINISHED'; end if;
  if m.phase <> 'question' or p_index <> m.current_index then raise exception 'WRONG_QUESTION'; end if;
  if now() < m.phase_started_at then raise exception 'NOT_STARTED'; end if;
  v_el := extract(epoch from (now() - m.phase_started_at));
  if v_el > m.time_limit + 1 then raise exception 'TOO_LATE'; end if;
  if exists (select 1 from public.answers a where a.match_id = p_match and a.player_id = auth.uid() and a.question_index = p_index) then raise exception 'ALREADY_ANSWERED'; end if;
  select * into q from public.questions where id = m.question_ids[p_index + 1];
  v_ok := p_choice = q.correct_index and v_el <= m.time_limit + 1;
  if v_ok then
    if m.mode = 'speed' then v_base := 50; v_bonus := 150; else v_base := 100; v_bonus := 50; end if;
    v_pts := v_base + round(v_bonus * (1 - least(v_el, m.time_limit) / m.time_limit))::int;
  end if;
  insert into public.answers (match_id, player_id, question_index, chosen, is_correct, points) values (p_match, auth.uid(), p_index, p_choice, v_ok, v_pts);
  update public.match_players mp set score = mp.score + v_pts, correct = mp.correct + (v_ok)::int, answered_index = p_index
    where mp.match_id = p_match and mp.player_id = auth.uid();
  perform public._mp_advance(p_match);                                     -- all answered -> reveal immediately
  return jsonb_build_object('accepted', true);                              -- result is revealed for everybody at the same time
end $$;

-- Full snapshot for one client. The correct answer appears only in the reveal phase (and after the match).
create or replace function public.mp_get(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.matches; q public.questions; v_players jsonb; v_q jsonb := null; v_rev jsonb := null; v_mine int; v_started boolean;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind = 'room';
  if not found or not public.is_match_member(p_match) then raise exception 'NOT_IN_MATCH'; end if;
  v_started := now() >= m.phase_started_at or m.current_index > 0;
  select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'avatar', p.avatar, 'level', p.level, 'score', mp.score, 'correct', mp.correct,
      'answered', mp.answered_index >= m.current_index and m.status = 'playing', 'placement', mp.placement, 'xp', mp.xp_awarded,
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
    'question', v_q, 'my_choice', v_mine, 'reveal', v_rev, 'xp_total_awarded', m.xp_awarded);
end $$;

revoke all on function public.create_room_v2(text, uuid, text, text, int, text, int), public.join_room(text), public.leave_room(uuid), public.start_match(uuid),
  public.mp_tick(uuid), public.mp_answer(uuid, int, int), public.mp_get(uuid) from public, anon;
grant execute on function public.create_room_v2(text, uuid, text, text, int, text, int), public.join_room(text), public.leave_room(uuid), public.start_match(uuid),
  public.mp_tick(uuid), public.mp_answer(uuid, int, int), public.mp_get(uuid) to authenticated;
-- the old room-less helpers stay but the old 2-arg create_room and submit_answer are replaced by the v2 flow
revoke all on function public.submit_answer(uuid, int, int) from public, anon, authenticated;
commit;
