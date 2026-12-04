-- Phase 6 / migration 2: profile photos (Supabase Storage). One image per user at <user id>.jpg, max 100 KB, JPEG only (the app resizes to 256x256).
-- The photo is stored in profiles.avatar as 'ph:<path>' so every screen that shows an avatar shows the photo; avatar_prev is the fallback.
begin;
alter table public.profiles add column if not exists avatar_prev text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('profile-photos', 'profile-photos', true, 102400, array['image/jpeg'])
on conflict (id) do update set public = true, file_size_limit = 102400, allowed_mime_types = array['image/jpeg'];

create or replace function public._can_moderate_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid;
begin
  if auth.uid() is null then return false; end if;
  begin v_uid := split_part(p_name, '.', 1)::uuid; exception when others then return false; end;
  if public.is_admin() then return true; end if;
  return exists (select 1 from public.rooms r join public.room_players rp on rp.room_id = r.id
                 where r.host = auth.uid() and rp.player_id = v_uid and r.status in ('lobby','starting','playing'));
end $$;
revoke all on function public._can_moderate_photo(text) from public, anon;
grant execute on function public._can_moderate_photo(text) to authenticated;

drop policy if exists photo_read on storage.objects; drop policy if exists photo_insert on storage.objects;
drop policy if exists photo_update on storage.objects; drop policy if exists photo_delete on storage.objects;
create policy photo_read on storage.objects for select to authenticated using (bucket_id = 'profile-photos');
create policy photo_insert on storage.objects for insert to authenticated with check (bucket_id = 'profile-photos' and name = (select auth.uid())::text || '.jpg');
create policy photo_update on storage.objects for update to authenticated using (bucket_id = 'profile-photos' and name = (select auth.uid())::text || '.jpg')
  with check (bucket_id = 'profile-photos' and name = (select auth.uid())::text || '.jpg');
create policy photo_delete on storage.objects for delete to authenticated using (bucket_id = 'profile-photos' and (name = (select auth.uid())::text || '.jpg' or public._can_moderate_photo(name)));

create or replace function public.set_photo() returns void language plpgsql security definer set search_path = '' as $$
declare v_name text := auth.uid()::text || '.jpg';
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from storage.objects where bucket_id = 'profile-photos' and name = v_name) then raise exception 'NO_PHOTO'; end if;
  update public.profiles set avatar_prev = case when avatar like 'ph:%' then avatar_prev else avatar end,
    avatar = 'ph:' || v_name || '?v=' || extract(epoch from now())::bigint where id = auth.uid();
end $$;

-- self (no args), admin (any player), or the host of a live room the player is in
create or replace function public.clear_photo(p_player uuid default null) returns void language plpgsql security definer set search_path = '' as $$
declare v_t uuid := coalesce(p_player, auth.uid());
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if v_t <> auth.uid() and not public._can_moderate_photo(v_t::text || '.jpg') then raise exception 'NOT_ALLOWED'; end if;
  update public.profiles set avatar = coalesce(avatar_prev, '🎮'), avatar_prev = null where id = v_t and avatar like 'ph:%';
end $$;
revoke all on function public.set_photo(), public.clear_photo(uuid) from public, anon;
grant execute on function public.set_photo(), public.clear_photo(uuid) to authenticated;
commit;
