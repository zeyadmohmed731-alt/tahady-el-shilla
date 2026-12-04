-- phase7_006: room_get also returns rounds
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
    'question_count', r.question_count, 'difficulty', r.difficulty, 'time_limit', r.time_limit, 'match_id', r.match_id, 'teams', r.teams, 'rounds', r.rounds, 'my_prediction', (select pr.predicted from public.room_predictions pr where pr.room_id = p_room and pr.player_id = auth.uid()), 'players', coalesce(v_players, '[]'::jsonb));
end $function$;
revoke all on function public.room_get(uuid) from public, anon;
grant execute on function public.room_get(uuid) to authenticated;
