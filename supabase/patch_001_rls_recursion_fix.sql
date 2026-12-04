begin;
-- ===== RLS helper functions (break policy recursion) =====
-- SECURITY DEFINER runs as the function owner and bypasses RLS on the table it reads,
-- so policies on room_players / match_players no longer query themselves.
-- search_path is empty: every object is schema-qualified (no search_path hijacking).
create or replace function public.is_room_member(p_room uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.room_players
                 where room_id = p_room and player_id = (select auth.uid()));
$$;
create or replace function public.is_match_member(p_match uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.match_players
                 where match_id = p_match and player_id = (select auth.uid()));
$$;
revoke all on function public.is_room_member(uuid), public.is_match_member(uuid) from public, anon;
grant execute on function public.is_room_member(uuid), public.is_match_member(uuid) to authenticated;

drop policy if exists room_read  on rooms;
drop policy if exists rp_read    on room_players;
drop policy if exists match_read on matches;
drop policy if exists mp_read    on match_players;
create policy room_read on rooms for select using (host = (select auth.uid()) or public.is_room_member(id));
create policy rp_read on room_players for select using (public.is_room_member(room_id));
create policy match_read on matches for select using (public.is_match_member(id));
create policy mp_read on match_players for select using (public.is_match_member(match_id));

-- Execute privileges: PostgreSQL grants EXECUTE to PUBLIC by default, so revoke it explicitly.
revoke all on function public.create_room(text), public.join_room(text), public.start_match(uuid),
  public.submit_answer(uuid, int, int), public.handle_new_user() from public, anon;
grant execute on function public.create_room(text), public.join_room(text), public.start_match(uuid),
  public.submit_answer(uuid, int, int) to authenticated;
commit;
