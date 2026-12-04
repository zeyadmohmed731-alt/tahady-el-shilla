-- Phase 6 / migration 1: confidence wager in multiplayer + room chat (members only, rate limit, length cap, word filter, host mute/kick).
begin;

-- ===== confidence wager =====
alter table public.answers add column if not exists wager int not null default 0;
drop function if exists public.mp_answer(uuid, int, int);
create or replace function public.mp_answer(p_match uuid, p_index int, p_choice int, p_wager int default 0) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m public.matches; q public.questions; v_el numeric; v_ok boolean; v_pts int := 0; v_base int; v_bonus int; v_delta int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_choice not between 0 and 3 then raise exception 'BAD_CHOICE'; end if;
  if p_wager is null or p_wager not between 0 and 10 then raise exception 'BAD_WAGER'; end if;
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
    v_pts := v_base + round(v_bonus * (1 - least(v_el, m.time_limit) / m.time_limit))::int + p_wager;   -- right: normal points + the stake
  else
    v_pts := -p_wager;                                                                                   -- wrong: lose the stake
  end if;
  insert into public.answers (match_id, player_id, question_index, chosen, is_correct, points, wager) values (p_match, auth.uid(), p_index, p_choice, v_ok, v_pts, p_wager);
  update public.match_players mp set score = greatest(0, mp.score + v_pts), correct = mp.correct + (v_ok)::int, answered_index = p_index
    where mp.match_id = p_match and mp.player_id = auth.uid();                                           -- score never goes below 0
  perform public._mp_advance(p_match);
  return jsonb_build_object('accepted', true);
end $$;
revoke all on function public.mp_answer(uuid, int, int, int) from public, anon;
grant execute on function public.mp_answer(uuid, int, int, int) to authenticated;

-- ===== chat tables =====
create table if not exists public.room_messages (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms on delete cascade,
  player_id uuid not null references public.profiles on delete cascade,
  username text not null, body text not null check (char_length(body) between 1 and 200),
  created_at timestamptz not null default now());
create index if not exists room_messages_idx on public.room_messages (room_id, created_at desc);
create table if not exists public.room_mutes (room_id uuid not null references public.rooms on delete cascade, player_id uuid not null references public.profiles on delete cascade, primary key (room_id, player_id));
create table if not exists public.room_bans (room_id uuid not null references public.rooms on delete cascade, player_id uuid not null references public.profiles on delete cascade, primary key (room_id, player_id));
alter table public.room_messages enable row level security; alter table public.room_mutes enable row level security; alter table public.room_bans enable row level security;
drop policy if exists rm_read on public.room_messages; create policy rm_read on public.room_messages for select to authenticated using (public.is_room_member(room_id));
drop policy if exists rmu_read on public.room_mutes; create policy rmu_read on public.room_mutes for select to authenticated using (public.is_room_member(room_id));
revoke all on public.room_messages, public.room_mutes, public.room_bans from authenticated, anon;
grant select on public.room_messages, public.room_mutes to authenticated;
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin alter publication supabase_realtime add table public.room_messages; exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.room_mutes; exception when duplicate_object then null; end;
  end if;
end $$;

-- ===== word filter (Arabic + English). Whole-word match after normalising, plus a few stems. Rejects the message, never edits it. =====
create or replace function public._chat_bad(p_text text) returns boolean language plpgsql immutable set search_path = '' as $$
declare t text; w text; en text[] := array['fuck','fucking','fucker','shit','bitch','asshole','dick','pussy','cunt','bastard','slut','whore','nigger','nigga','motherfucker'];
  ar_words text[] := array['كس','زب','طيز','عرص','خول','متناك','منيك','شرموط','شرموطه','قحبه','لبوه','ابن الكلب','ابن الوسخه','كسمك','كسم','كسامك','احا','ايري','زبي','نيك','نيكني'];
  ar_stems text[] := array['كسمك','كسام','شرموط','متناك','منيو','قحب','ابن المتناك','ابو المتناك','يلعن'];
begin
  t := lower(p_text);
  t := regexp_replace(t, '[\u0610-\u061A\u064B-\u065F\u0670\u0640]', '', 'g');                -- diacritics, tatweel
  t := translate(t, 'أإآىةؤئ', 'اايهوي');                                                     -- letter variants
  t := regexp_replace(t, '(.)\1{2,}', '\1', 'g');                                           -- collapse repeated letters (fuuuck)
  t := translate(t, '01345@$', 'oieass');                                                      -- simple leetspeak
  if t ~ 'https?://|www\.|\.(com|net|org|io|ly|me)\M' then return true; end if;               -- no links in chat
  foreach w in array regexp_split_to_array(regexp_replace(t, '[^[:alnum:]\u0600-\u06FF ]', ' ', 'g'), '\s+') loop
    if w = any(en) or w = any(ar_words) then return true; end if;
  end loop;
  foreach w in array ar_stems loop if position(w in t) > 0 then return true; end if; end loop;
  foreach w in array array['fuck','nigger'] loop if position(w in regexp_replace(t, '[^a-z]', '', 'g')) > 0 then return true; end if; end loop;
  return false;
end $$;

create or replace function public.send_room_message(p_room uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_body text := btrim(coalesce(p_body, '')); v_name text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not public.is_room_member(p_room) then raise exception 'NOT_IN_ROOM'; end if;
  if char_length(v_body) < 1 then raise exception 'EMPTY_MESSAGE'; end if;
  if char_length(v_body) > 200 then raise exception 'MESSAGE_TOO_LONG'; end if;
  if exists (select 1 from public.room_mutes where room_id = p_room and player_id = auth.uid()) then raise exception 'MUTED'; end if;
  if (select count(*) from public.room_messages where room_id = p_room and player_id = auth.uid() and created_at > now() - interval '10 seconds') >= 4 then raise exception 'RATE_LIMITED'; end if;
  if public._chat_bad(v_body) then raise exception 'BAD_WORDS'; end if;
  select username into v_name from public.profiles where id = auth.uid();
  insert into public.room_messages (room_id, player_id, username, body) values (p_room, auth.uid(), v_name, v_body);
end $$;

create or replace function public.mute_player(p_room uuid, p_player uuid, p_mute boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.rooms where id = p_room and host = auth.uid()) then raise exception 'NOT_HOST'; end if;
  if p_player = auth.uid() then raise exception 'SELF_ACTION'; end if;
  if p_mute then insert into public.room_mutes (room_id, player_id) values (p_room, p_player) on conflict do nothing;
  else delete from public.room_mutes where room_id = p_room and player_id = p_player; end if;
end $$;

create or replace function public.kick_player(p_room uuid, p_player uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from public.rooms where id = p_room and host = auth.uid()) then raise exception 'NOT_HOST'; end if;
  if p_player = auth.uid() then raise exception 'SELF_ACTION'; end if;
  insert into public.room_bans (room_id, player_id) values (p_room, p_player) on conflict do nothing;
  delete from public.room_players where room_id = p_room and player_id = p_player;
end $$;

-- joining checks the ban list
create or replace function public.join_room(p_code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.rooms;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_code !~ '^[0-9]{6}$' then raise exception 'BAD_CODE'; end if;
  select * into r from public.rooms where code = p_code for update;
  if not found or r.status = 'finished' then raise exception 'ROOM_NOT_FOUND'; end if;
  if exists (select 1 from public.room_bans where room_id = r.id and player_id = auth.uid()) then raise exception 'REMOVED_FROM_ROOM'; end if;
  if public.is_room_member(r.id) then return r.id; end if;
  if r.status <> 'lobby' then raise exception 'ROOM_STARTED'; end if;
  if (select count(*) from public.room_players where room_id = r.id) >= 8 then raise exception 'ROOM_FULL'; end if;
  insert into public.room_players (room_id, player_id) values (r.id, auth.uid()) on conflict do nothing;
  return r.id;
end $$;

revoke all on function public._chat_bad(text) from public, anon, authenticated;
revoke all on function public.send_room_message(uuid, text), public.mute_player(uuid, uuid, boolean), public.kick_player(uuid, uuid), public.join_room(text) from public, anon;
grant execute on function public.send_room_message(uuid, text), public.mute_player(uuid, uuid, boolean), public.kick_player(uuid, uuid), public.join_room(text) to authenticated;
commit;
