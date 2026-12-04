-- phase7_004: predict the winner (lobby pick, +20 XP if right, ranked matches only)
create table if not exists public.room_predictions (
  room_id uuid not null references public.rooms(id) on delete cascade,
  player_id uuid not null references public.profiles(id) on delete cascade,
  predicted uuid not null references public.profiles(id) on delete cascade,
  primary key (room_id, player_id));
alter table public.room_predictions enable row level security;
revoke all on public.room_predictions from authenticated, anon;

create or replace function public.set_prediction(p_room uuid, p_predicted uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.rooms where id = p_room and status = 'lobby') then raise exception 'ROOM_STARTED'; end if;
  if not public.is_room_member(p_room) then raise exception 'NOT_IN_ROOM'; end if;
  if p_predicted = auth.uid() then raise exception 'SELF_PREDICTION'; end if;
  if not exists (select 1 from public.room_players where room_id = p_room and player_id = p_predicted) then raise exception 'NOT_IN_ROOM'; end if;
  insert into public.room_predictions (room_id, player_id, predicted) values (p_room, auth.uid(), p_predicted)
    on conflict (room_id, player_id) do update set predicted = excluded.predicted;
end $$;
revoke all on function public.set_prediction(uuid, uuid) from public, anon;
grant execute on function public.set_prediction(uuid, uuid) to authenticated;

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
  if m.ranked and v_n >= 2 then   -- winner predictions: +20 XP when the player you picked finished first
    for v_u in select pr.player_id from public.room_predictions pr
               join public.match_players w on w.match_id = p_match and w.player_id = pr.predicted and w.placement = 1
               join public.match_players me on me.match_id = p_match and me.player_id = pr.player_id
               where pr.room_id = m.room_id loop
      perform public.grant_xp(v_u.player_id, 20, 'prediction', p_match);
      update public.match_players set xp_awarded = xp_awarded + 20 where match_id = p_match and player_id = v_u.player_id;
    end loop;
  end if;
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
    'my_prediction', (select pr.predicted from public.room_predictions pr where pr.room_id = m.room_id and pr.player_id = auth.uid()),
    'prediction_hit', case when m.status = 'finished' then exists (select 1 from public.room_predictions pr join public.match_players w on w.match_id = p_match and w.player_id = pr.predicted and w.placement = 1
                                                                 where pr.room_id = m.room_id and pr.player_id = auth.uid()) else null end,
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
    'question_count', r.question_count, 'difficulty', r.difficulty, 'time_limit', r.time_limit, 'match_id', r.match_id, 'teams', r.teams, 'my_prediction', (select pr.predicted from public.room_predictions pr where pr.room_id = p_room and pr.player_id = auth.uid()), 'players', coalesce(v_players, '[]'::jsonb));
end $function$;

revoke all on function public.mp_get(uuid), public.room_get(uuid) from public, anon;
grant execute on function public.mp_get(uuid), public.room_get(uuid) to authenticated;
revoke all on function public._mp_finish(uuid) from public, anon, authenticated;
