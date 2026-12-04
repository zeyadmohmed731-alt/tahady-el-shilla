-- phase7_001: team mode (2 teams per room, team score = sum of members' scores)
alter table public.rooms add column if not exists teams boolean not null default false;
alter table public.room_players add column if not exists team smallint check (team in (1, 2));
alter table public.matches add column if not exists teams boolean not null default false;
alter table public.match_players add column if not exists team smallint check (team in (1, 2));

create or replace function public.set_room_teams(p_room uuid, p_on boolean) returns void language plpgsql security definer set search_path = '' as $$
declare v_u record; v_t1 int := 0; v_t2 int := 0;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.rooms where id = p_room and host = auth.uid() and status = 'lobby') then raise exception 'NOT_HOST'; end if;
  update public.rooms set teams = coalesce(p_on, false) where id = p_room;
  if p_on then
    for v_u in select player_id from public.room_players where room_id = p_room order by joined_at loop
      if v_t1 <= v_t2 then update public.room_players set team = 1 where room_id = p_room and player_id = v_u.player_id; v_t1 := v_t1 + 1;
      else update public.room_players set team = 2 where room_id = p_room and player_id = v_u.player_id; v_t2 := v_t2 + 1; end if;
    end loop;
  else update public.room_players set team = null where room_id = p_room; end if;
end $$;

create or replace function public.set_team(p_room uuid, p_team int) returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_team not in (1, 2) then raise exception 'BAD_TEAM'; end if;
  if not exists (select 1 from public.rooms where id = p_room and teams and status = 'lobby') then raise exception 'TEAMS_OFF'; end if;
  update public.room_players set team = p_team where room_id = p_room and player_id = auth.uid();
  if not found then raise exception 'NOT_IN_ROOM'; end if;
end $$;
revoke all on function public.set_room_teams(uuid, boolean), public.set_team(uuid, int) from public, anon;
grant execute on function public.set_room_teams(uuid, boolean), public.set_team(uuid, int) to authenticated;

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
      order by case when r.difficulty = 'mixed' then 0 when q.difficulty = r.difficulty then 0 else 1 end, random() limit r.question_count) s;
  end if;
  if v_ids is null then raise exception 'NO_QUESTIONS'; end if;
  insert into public.matches (room_id, category, kind, ranked, question_ids, current_index, phase, phase_started_at, question_started_at,
                              difficulty, time_limit, mode, teams)
    values (p_room, r.category, 'room', r.quiz_id is null, v_ids, 0, 'question', now() + interval '5 seconds', now() + interval '5 seconds',
            case when r.difficulty = 'mixed' then null else r.difficulty end, r.time_limit, r.mode, r.teams) returning id into v_match;
  insert into public.match_players (match_id, player_id, team) select v_match, rp.player_id, rp.team from public.room_players rp where rp.room_id = p_room;
  update public.rooms set status = 'starting', match_id = v_match where id = p_room;
  for v_u in select rp.player_id from public.room_players rp where rp.room_id = p_room and rp.player_id <> auth.uid() loop
    perform public.notify(v_u.player_id, 'match_start', jsonb_build_object('room_id', p_room, 'name', r.name));
  end loop;
  return v_match;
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
                             else rank() over (order by x.score desc, x.correct desc) end as pl
    from (select player_id, score, correct, sum(score) over (partition by team) as tscore from public.match_players where match_id = p_match) x) s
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
      'answered', mp.answered_index >= m.current_index and m.status = 'playing', 'placement', mp.placement, 'team', mp.team, 'xp', mp.xp_awarded,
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
CREATE OR REPLACE FUNCTION public.room_get(p_room uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.rooms; v_players jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into r from public.rooms where id = p_room;
  if not found or not public.is_room_member(p_room) then raise exception 'ROOM_NOT_FOUND'; end if;
  select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'avatar', p.avatar, 'level', p.level, 'is_host', p.id = r.host, 'team', rp.team) order by rp.joined_at, p.username)
    into v_players from public.room_players rp join public.profiles p on p.id = rp.player_id where rp.room_id = p_room;
  return jsonb_build_object('id', r.id, 'code', r.code, 'name', r.name, 'host', r.host, 'status', r.status, 'category', r.category, 'mode', r.mode,
    'question_count', r.question_count, 'difficulty', r.difficulty, 'time_limit', r.time_limit, 'match_id', r.match_id, 'teams', r.teams, 'players', coalesce(v_players, '[]'::jsonb));
end $function$;

revoke all on function public.start_match(uuid), public.mp_get(uuid), public.room_get(uuid) from public, anon;
grant execute on function public.start_match(uuid), public.mp_get(uuid), public.room_get(uuid) to authenticated;
revoke all on function public._mp_finish(uuid) from public, anon, authenticated;
