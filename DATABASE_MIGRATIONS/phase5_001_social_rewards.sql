-- Phase 5 / migration 1: avatars, achievements, friends, leaderboards, stats, history, admin. Idempotent.
begin;

-- ===== avatars (30 original cartoon avatars; the art lives in public/avatars/*.svg) =====
create table if not exists public.avatars (code text primary key, name_ar text not null, name_en text not null, rarity text not null check (rarity in ('common','rare','epic','legendary')), unlock_level int not null default 1);
alter table public.avatars enable row level security;
drop policy if exists avatars_read on public.avatars; create policy avatars_read on public.avatars for select to authenticated using (true);
grant select on public.avatars to authenticated;
insert into public.avatars (code, name_ar, name_en, rarity, unlock_level) values
  ('av01','لاعب جيمر','Gamer','common',1),
  ('av02','نجم الكرة','Striker','common',1),
  ('av03','العبقري','Genius','common',1),
  ('av04','النينجا','Ninja','common',1),
  ('av05','الضاحك','Joker','common',1),
  ('av06','العالم','Scientist','common',1),
  ('av07','الملك','King','common',1),
  ('av08','البطل','Champion','common',1),
  ('av09','الغامض','Mystery','common',1),
  ('av10','الكابتن','Captain','common',1),
  ('av11','الرحّالة','Explorer','common',1),
  ('av12','الفنان','Artist','common',1),
  ('av13','المبرمج','Coder','common',1),
  ('av14','الطيّار','Pilot','common',1),
  ('av15','الشيف','Chef','common',1),
  ('av16','الدرّاج','Biker','common',1),
  ('av17','الموسيقار','Maestro','common',1),
  ('av18','الحارس','Keeper','common',1),
  ('av19','الساحر','Wizard','rare',3),
  ('av20','الفارس','Knight','rare',3),
  ('av21','رائد الفضاء','Astronaut','rare',3),
  ('av22','القرصان','Pirate','rare',3),
  ('av23','المحقق','Detective','rare',3),
  ('av24','الروبوت','Robo','rare',3),
  ('av25','التنين','Dragon','epic',6),
  ('av26','الفينيق','Phoenix','epic',6),
  ('av27','سيّد الجليد','Frost Lord','epic',6),
  ('av28','سيّد البرق','Storm Lord','epic',6),
  ('av29','الإمبراطور','Emperor','legendary',10),
  ('av30','أسطورة الشلة','Shilla Legend','legendary',10)
on conflict (code) do update set name_ar = excluded.name_ar, name_en = excluded.name_en, rarity = excluded.rarity, unlock_level = excluded.unlock_level;

-- avatar can only be changed through this function (level check on the server)
revoke update (avatar) on public.profiles from authenticated;
create or replace function public.set_avatar(p_avatar text) returns void language plpgsql security definer set search_path = '' as $$
declare v_level int;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select level into v_level from public.profiles where id = auth.uid();
  if p_avatar in ('🎮','⚽','🧠','🔥','🚀','👑','🦁','🐺') then update public.profiles set avatar = p_avatar where id = auth.uid(); return; end if;
  if not exists (select 1 from public.avatars a where a.code = p_avatar and a.unlock_level <= v_level) then raise exception 'AVATAR_LOCKED'; end if;
  update public.profiles set avatar = p_avatar where id = auth.uid();
end $$;

-- ===== achievements =====
alter table public.achievements add column if not exists icon text not null default '🏆';
alter table public.achievements add column if not exists desc_ar text not null default '';
alter table public.achievements add column if not exists desc_en text not null default '';
insert into public.achievements (code, title_ar, title_en, xp_reward, icon, desc_ar, desc_en) values
 ('first_game','أول مباراة','First Game',20,'🎯','أنهِ أول مباراة','Finish your first match'),
 ('first_win','أول فوز','First Win',50,'🥇','اربح أول مباراة جماعية','Win your first multiplayer match'),
 ('wins_10','١٠ انتصارات','10 Wins',150,'🏆','اربح ١٠ مباريات جماعية','Win 10 multiplayer matches'),
 ('win_streak_3','٣ انتصارات متتالية','3 Win Streak',100,'🔥','اربح ٣ مباريات جماعية متتالية','Win 3 multiplayer matches in a row'),
 ('correct_100','١٠٠ إجابة صحيحة','100 Correct',100,'✅','أجب ١٠٠ إجابة صحيحة','Give 100 correct answers'),
 ('correct_500','٥٠٠ إجابة صحيحة','500 Correct',300,'💯','أجب ٥٠٠ إجابة صحيحة','Give 500 correct answers'),
 ('games_25','٢٥ مباراة','25 Games',100,'🎮','العب ٢٥ مباراة','Play 25 matches'),
 ('perfect_game','نتيجة كاملة','Perfect Game',50,'💎','أجب كل أسئلة مباراة (٥+) صح','Answer every question right in a match (5+)'),
 ('level_5','المستوى ٥','Level 5',100,'⭐','اوصل للمستوى ٥','Reach level 5'),
 ('level_10','المستوى ١٠','Level 10',250,'🌟','اوصل للمستوى ١٠','Reach level 10'),
 ('streak_3','٣ أيام متتالية','3-Day Streak',100,'📅','أكمل التحدي اليومي ٣ أيام متتالية','Complete the daily challenge 3 days in a row'),
 ('streak_7','٧ أيام متتالية','7-Day Streak',250,'🗓️','أكمل التحدي اليومي ٧ أيام متتالية','Complete the daily challenge 7 days in a row')
on conflict (code) do update set title_ar = excluded.title_ar, title_en = excluded.title_en, xp_reward = excluded.xp_reward, icon = excluded.icon, desc_ar = excluded.desc_ar, desc_en = excluded.desc_en;
grant select on public.achievements, public.player_achievements to authenticated;

create or replace function public.check_achievements(p_player uuid) returns void language plpgsql security definer set search_path = '' as $$
declare v_games int; v_wins int; v_correct int; v_streak int := 0; v_level int; v_perfect boolean; v_daily int; r record; v_code text; v_new boolean; v_cnt int;
begin
  select count(*) into v_games from public.match_players mp join public.matches m on m.id = mp.match_id where mp.player_id = p_player and m.status = 'finished';
  select count(*) into v_wins from public.match_players mp join public.matches m on m.id = mp.match_id
    where mp.player_id = p_player and m.status = 'finished' and m.kind = 'room' and mp.placement = 1 and (select count(*) from public.match_players x where x.match_id = m.id) >= 2;
  select coalesce(sum(mp.correct), 0) into v_correct from public.match_players mp join public.matches m on m.id = mp.match_id where mp.player_id = p_player and m.status = 'finished';
  for r in select mp.placement, (select count(*) from public.match_players x where x.match_id = m.id) as n from public.match_players mp join public.matches m on m.id = mp.match_id
           where mp.player_id = p_player and m.status = 'finished' and m.kind = 'room' order by m.finished_at desc limit 10 loop
    exit when not (r.placement = 1 and r.n >= 2); v_streak := v_streak + 1;
  end loop;
  select level, streak into v_level, v_daily from public.profiles where id = p_player;
  select exists (select 1 from public.match_players mp join public.matches m on m.id = mp.match_id where mp.player_id = p_player and m.status = 'finished'
                 and cardinality(m.question_ids) >= 5 and mp.correct = cardinality(m.question_ids)) into v_perfect;
  foreach v_code in array array['first_game','first_win','wins_10','win_streak_3','correct_100','correct_500','games_25','perfect_game','level_5','level_10','streak_3','streak_7'] loop
    if (v_code = 'first_game' and v_games >= 1) or (v_code = 'first_win' and v_wins >= 1) or (v_code = 'wins_10' and v_wins >= 10) or (v_code = 'win_streak_3' and v_streak >= 3)
       or (v_code = 'correct_100' and v_correct >= 100) or (v_code = 'correct_500' and v_correct >= 500) or (v_code = 'games_25' and v_games >= 25)
       or (v_code = 'perfect_game' and v_perfect) or (v_code = 'level_5' and v_level >= 5) or (v_code = 'level_10' and v_level >= 10)
       or (v_code = 'streak_3' and v_daily >= 3) or (v_code = 'streak_7' and v_daily >= 7) then
      insert into public.player_achievements (player_id, code) values (p_player, v_code) on conflict do nothing;
      get diagnostics v_cnt = row_count; v_new := v_cnt > 0;
      if v_new then
        perform public.grant_xp(p_player, (select xp_reward from public.achievements where code = v_code), 'achievement', null);
        perform public.notify(p_player, 'achievement', jsonb_build_object('code', v_code));
      end if;
    end if;
  end loop;
end $$;
revoke all on function public.check_achievements(uuid) from public, anon, authenticated;

-- ===== friends (all writes through functions) =====
revoke insert, update, delete on public.friendships from authenticated;
grant select on public.friendships to authenticated;

create or replace function public.send_friend_request(p_username text) returns text language plpgsql security definer set search_path = '' as $$
declare v_t uuid; v_me text; f public.friendships;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select id into v_t from public.profiles where lower(username) = lower(btrim(p_username));
  if v_t is null then raise exception 'USER_NOT_FOUND'; end if;
  if v_t = auth.uid() then raise exception 'SELF_REQUEST'; end if;
  select * into f from public.friendships where (requester = auth.uid() and addressee = v_t) or (requester = v_t and addressee = auth.uid()) limit 1;
  if found then
    if f.status = 'accepted' then raise exception 'ALREADY_FRIENDS'; end if;
    if f.requester = auth.uid() then raise exception 'ALREADY_SENT'; end if;
    update public.friendships set status = 'accepted' where id = f.id;                    -- they had asked me first: accept
    select username into v_me from public.profiles where id = auth.uid();
    perform public.notify(v_t, 'friend_accept', jsonb_build_object('from', v_me, 'id', auth.uid()));
    return 'accepted';
  end if;
  insert into public.friendships (requester, addressee, status) values (auth.uid(), v_t, 'pending');
  select username into v_me from public.profiles where id = auth.uid();
  perform public.notify(v_t, 'friend_request', jsonb_build_object('from', v_me, 'id', auth.uid()));
  return 'sent';
end $$;

create or replace function public.respond_friend_request(p_id uuid, p_accept boolean) returns void language plpgsql security definer set search_path = '' as $$
declare f public.friendships; v_me text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into f from public.friendships where id = p_id and addressee = auth.uid() and status = 'pending' for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if p_accept then
    update public.friendships set status = 'accepted' where id = p_id;
    select username into v_me from public.profiles where id = auth.uid();
    perform public.notify(f.requester, 'friend_accept', jsonb_build_object('from', v_me, 'id', auth.uid()));
  else delete from public.friendships where id = p_id; end if;
end $$;

create or replace function public.remove_friend(p_other uuid) returns void language sql security definer set search_path = '' as $$
  delete from public.friendships where (requester = auth.uid() and addressee = p_other) or (requester = p_other and addressee = auth.uid());
$$;

create or replace function public.list_friends() returns table(friendship_id uuid, friend_id uuid, username text, avatar text, level int, status text)
language sql stable security definer set search_path = '' as $$
  select f.id, p.id, p.username, p.avatar, p.level,
         case when f.status = 'accepted' then 'accepted' when f.addressee = auth.uid() then 'incoming' else 'outgoing' end
  from public.friendships f join public.profiles p on p.id = case when f.requester = auth.uid() then f.addressee else f.requester end
  where auth.uid() in (f.requester, f.addressee) order by p.username;
$$;

create or replace function public.invite_friend(p_room uuid, p_friend uuid) returns void language plpgsql security definer set search_path = '' as $$
declare r public.rooms; v_me text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into r from public.rooms where id = p_room;
  if not found or not public.is_room_member(p_room) or r.status <> 'lobby' then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.friendships f where f.status = 'accepted' and ((f.requester = auth.uid() and f.addressee = p_friend) or (f.requester = p_friend and f.addressee = auth.uid()))) then raise exception 'NOT_FRIENDS'; end if;
  select username into v_me from public.profiles where id = auth.uid();
  perform public.notify(p_friend, 'room_invite', jsonb_build_object('room_id', p_room, 'code', r.code, 'name', r.name, 'from', v_me));
end $$;

-- ===== stats / history / leaderboard =====
create or replace function public.my_stats() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_games int; v_rooms int; v_wins int; v_best int; v_correct int; p public.profiles;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into p from public.profiles where id = auth.uid();
  select count(*), coalesce(max(mp.score), 0), coalesce(sum(mp.correct), 0) into v_games, v_best, v_correct
    from public.match_players mp join public.matches m on m.id = mp.match_id where mp.player_id = auth.uid() and m.status = 'finished';
  select count(*), count(*) filter (where mp.placement = 1) into v_rooms, v_wins from public.match_players mp join public.matches m on m.id = mp.match_id
    where mp.player_id = auth.uid() and m.status = 'finished' and m.kind = 'room';
  return jsonb_build_object('games', v_games, 'room_games', v_rooms, 'wins', v_wins, 'win_rate', case when v_rooms = 0 then 0 else round(100.0 * v_wins / v_rooms) end,
    'best_score', v_best, 'correct', v_correct, 'xp', p.xp, 'level', p.level, 'streak', p.streak,
    'achievements', coalesce((select jsonb_agg(pa.code) from public.player_achievements pa where pa.player_id = auth.uid()), '[]'::jsonb));
end $$;

create or replace function public.my_history(p_limit int default 10) returns table(match_id uuid, kind text, category text, mode text, score int, correct int, total int, placement int, players int, xp int, finished_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select m.id, m.kind, m.category, m.mode, mp.score, mp.correct, cardinality(m.question_ids), mp.placement,
         (select count(*)::int from public.match_players x where x.match_id = m.id), mp.xp_awarded, m.finished_at
  from public.match_players mp join public.matches m on m.id = mp.match_id
  where mp.player_id = auth.uid() and m.status = 'finished' order by m.finished_at desc limit least(greatest(p_limit, 1), 50);
$$;

create or replace function public.leaderboard(p_metric text, p_period text, p_friends boolean default false, p_limit int default 50)
returns table(rank bigint, player_id uuid, username text, avatar text, level int, value bigint)
language plpgsql stable security definer set search_path = '' as $$
declare v_since timestamptz;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_metric not in ('xp','wins') or p_period not in ('week','month','all') then raise exception 'BAD_ARGS'; end if;
  v_since := case p_period when 'week' then date_trunc('week', now()) when 'month' then date_trunc('month', now()) else '-infinity'::timestamptz end;
  return query
  with fr as (select auth.uid() as id union select case when f.requester = auth.uid() then f.addressee else f.requester end
              from public.friendships f where f.status = 'accepted' and auth.uid() in (f.requester, f.addressee)),
  v as (
    select p.id as pid, case
      when p_metric = 'xp' and p_period = 'all' then p.xp::bigint
      when p_metric = 'xp' then coalesce((select sum(e.amount) from public.xp_events e where e.player = p.id and e.created_at >= v_since), 0)::bigint
      else (select count(*) from public.match_players mp join public.matches m on m.id = mp.match_id
            where mp.player_id = p.id and mp.placement = 1 and m.kind = 'room' and m.ranked and m.status = 'finished' and m.finished_at >= v_since
              and (select count(*) from public.match_players x where x.match_id = m.id) >= 2)::bigint end as val
    from public.profiles p where (not p_friends) or p.id in (select id from fr))
  select (row_number() over (order by v.val desc, p.username))::bigint, p.id, p.username, p.avatar, p.level, v.val
  from v join public.profiles p on p.id = v.pid where v.val > 0 order by 1 limit least(greatest(p_limit, 1), 100);
end $$;

-- ===== admin (is_admin checked on every call; set with: update profiles set is_admin = true where username = '...') =====
create or replace function public._need_admin() returns void language plpgsql security definer set search_path = '' as $$
begin if not public.is_admin() then raise exception 'NOT_ADMIN'; end if; end $$;
revoke all on function public._need_admin() from public, anon, authenticated;

create or replace function public.admin_stats() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._need_admin();
  return jsonb_build_object('players', (select count(*) from public.profiles), 'matches', (select count(*) from public.matches where status = 'finished'),
    'rooms', (select count(*) from public.rooms), 'questions', (select count(*) from public.questions where owner is null),
    'active_questions', (select count(*) from public.questions where owner is null and active), 'open_reports', (select count(*) from public.question_reports where status = 'open'),
    'by_category', coalesce((select jsonb_object_agg(category, n) from (select category, count(*) n from public.questions where owner is null and active group by category) s), '{}'::jsonb));
end $$;

create or replace function public.admin_list_questions(p_search text default null, p_category text default null, p_limit int default 30, p_offset int default 0)
returns table(id uuid, category text, difficulty text, body text, options jsonb, correct_index smallint, explanation text, active boolean, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._need_admin();
  return query select q.id, q.category, q.difficulty, q.body, q.options, q.correct_index, q.explanation, q.active, count(*) over ()
    from public.questions q where q.owner is null and (p_category is null or q.category = p_category)
      and (p_search is null or p_search = '' or q.body ilike '%' || replace(replace(p_search, '%', ''), '_', '') || '%')
    order by q.created_at desc nulls last, q.id limit least(p_limit, 100) offset greatest(p_offset, 0);
end $$;

create or replace function public._check_q(p_category text, p_difficulty text, p_body text, p_options jsonb, p_correct int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.categories where code = p_category) then raise exception 'BAD_CATEGORY'; end if;
  if p_difficulty not in ('easy','medium','hard') then raise exception 'BAD_DIFFICULTY'; end if;
  if p_body is null or char_length(p_body) not between 3 and 300 then raise exception 'BAD_BODY'; end if;
  if jsonb_typeof(p_options) <> 'array' or jsonb_array_length(p_options) <> 4 then raise exception 'BAD_OPTIONS'; end if;
  if p_correct is null or p_correct not between 0 and 3 then raise exception 'BAD_CORRECT'; end if;
  if (select count(distinct x) from jsonb_array_elements_text(p_options) x) <> 4 then raise exception 'DUPLICATE_OPTIONS'; end if;
end $$;
revoke all on function public._check_q(text, text, text, jsonb, int) from public, anon, authenticated;

create or replace function public.admin_upsert_question(p_id uuid, p_category text, p_difficulty text, p_body text, p_options jsonb, p_correct int, p_explanation text, p_active boolean default true)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform public._need_admin();
  perform public._check_q(p_category, p_difficulty, btrim(p_body), p_options, p_correct);
  if p_id is null then
    insert into public.questions (owner, category, difficulty, body, options, correct_index, explanation, active, source)
      values (null, p_category, p_difficulty, btrim(p_body), p_options, p_correct, nullif(btrim(coalesce(p_explanation, '')), ''), p_active, 'admin') returning id into v_id;
  else
    update public.questions set category = p_category, difficulty = p_difficulty, body = btrim(p_body), options = p_options, correct_index = p_correct,
      explanation = nullif(btrim(coalesce(p_explanation, '')), ''), active = p_active where id = p_id and owner is null returning id into v_id;
    if v_id is null then raise exception 'NOT_FOUND'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.admin_delete_question(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin perform public._need_admin(); delete from public.questions where id = p_id and owner is null; end $$;

create or replace function public.admin_import_questions(p_items jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare it jsonb; v_ins int := 0; v_skip int := 0; v_err jsonb := '[]'::jsonb; i int := 0; v_n int;
begin
  perform public._need_admin();
  if jsonb_typeof(p_items) <> 'array' then raise exception 'BAD_JSON'; end if;
  if jsonb_array_length(p_items) > 2000 then raise exception 'TOO_MANY'; end if;
  for it in select * from jsonb_array_elements(p_items) loop
    i := i + 1;
    begin
      perform public._check_q(it->>'category', it->>'difficulty', btrim(it->>'body'), it->'options', (it->>'correct_index')::int);
      insert into public.questions (owner, category, difficulty, body, options, correct_index, explanation, source)
        values (null, it->>'category', it->>'difficulty', btrim(it->>'body'), it->'options', (it->>'correct_index')::int, nullif(btrim(coalesce(it->>'explanation', '')), ''), 'import')
        on conflict do nothing;
      get diagnostics v_n = row_count;
      if v_n = 1 then v_ins := v_ins + 1; else v_skip := v_skip + 1; end if;
    exception when others then
      v_err := v_err || jsonb_build_array(jsonb_build_object('row', i, 'error', sqlerrm));
    end;
  end loop;
  return jsonb_build_object('inserted', v_ins, 'duplicates_skipped', v_skip, 'errors', v_err);
end $$;

create or replace function public.admin_upsert_category(p_code text, p_title_ar text, p_title_en text, p_icon text, p_sort int, p_active boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._need_admin();
  if p_code !~ '^[a-z][a-z0-9_]{1,20}$' then raise exception 'BAD_CODE'; end if;
  insert into public.categories (code, title_ar, title_en, icon, sort, active) values (p_code, p_title_ar, p_title_en, coalesce(p_icon, '❓'), coalesce(p_sort, 99), coalesce(p_active, true))
    on conflict (code) do update set title_ar = excluded.title_ar, title_en = excluded.title_en, icon = excluded.icon, sort = excluded.sort, active = excluded.active;
end $$;

create or replace function public.admin_reports() returns table(id uuid, question uuid, body text, options jsonb, correct_index smallint, reason text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._need_admin();
  return query select r.id, r.question, q.body, q.options, q.correct_index, r.reason, r.created_at from public.question_reports r join public.questions q on q.id = r.question
    where r.status = 'open' order by r.created_at limit 100;
end $$;

create or replace function public.admin_resolve_report(p_id uuid, p_action text) returns void language plpgsql security definer set search_path = '' as $$
declare v_q uuid;
begin
  perform public._need_admin();
  if p_action not in ('dismissed','fixed','hidden') then raise exception 'BAD_ACTION'; end if;
  update public.question_reports set status = p_action where id = p_id returning question into v_q;
  if p_action = 'hidden' and v_q is not null then update public.questions set active = false where id = v_q; end if;
end $$;

revoke all on function public.set_avatar(text), public.send_friend_request(text), public.respond_friend_request(uuid, boolean), public.remove_friend(uuid), public.list_friends(),
  public.invite_friend(uuid, uuid), public.my_stats(), public.my_history(int), public.leaderboard(text, text, boolean, int), public.admin_stats(),
  public.admin_list_questions(text, text, int, int), public.admin_upsert_question(uuid, text, text, text, jsonb, int, text, boolean), public.admin_delete_question(uuid),
  public.admin_import_questions(jsonb), public.admin_upsert_category(text, text, text, text, int, boolean), public.admin_reports(), public.admin_resolve_report(uuid, text) from public, anon;
grant execute on function public.set_avatar(text), public.send_friend_request(text), public.respond_friend_request(uuid, boolean), public.remove_friend(uuid), public.list_friends(),
  public.invite_friend(uuid, uuid), public.my_stats(), public.my_history(int), public.leaderboard(text, text, boolean, int), public.admin_stats(),
  public.admin_list_questions(text, text, int, int), public.admin_upsert_question(uuid, text, text, text, jsonb, int, text, boolean), public.admin_delete_question(uuid),
  public.admin_import_questions(jsonb), public.admin_upsert_category(text, text, text, text, int, boolean), public.admin_reports(), public.admin_resolve_report(uuid, text) to authenticated;
commit;
