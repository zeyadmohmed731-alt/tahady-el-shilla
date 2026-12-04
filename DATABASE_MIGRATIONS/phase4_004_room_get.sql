-- Phase 4 / migration 4: one read for the lobby (room + players with names). Members only.
begin;
create or replace function public.room_get(p_room uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.rooms; v_players jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into r from public.rooms where id = p_room;
  if not found or not public.is_room_member(p_room) then raise exception 'ROOM_NOT_FOUND'; end if;
  select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'avatar', p.avatar, 'level', p.level, 'is_host', p.id = r.host) order by rp.joined_at, p.username)
    into v_players from public.room_players rp join public.profiles p on p.id = rp.player_id where rp.room_id = p_room;
  return jsonb_build_object('id', r.id, 'code', r.code, 'name', r.name, 'host', r.host, 'status', r.status, 'category', r.category, 'mode', r.mode,
    'question_count', r.question_count, 'difficulty', r.difficulty, 'time_limit', r.time_limit, 'match_id', r.match_id, 'players', coalesce(v_players, '[]'::jsonb));
end $$;
revoke all on function public.room_get(uuid) from public, anon;
grant execute on function public.room_get(uuid) to authenticated;
commit;
