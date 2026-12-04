-- TAHADY EL SHILLA V2 — Phase 1 schema (Supabase / PostgreSQL)
create extension if not exists pgcrypto;

create table profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null check (char_length(username) between 3 and 20),
  avatar text default '🎮',
  xp int not null default 0,
  level int generated always as (1 + xp / 500) stored,
  streak int not null default 0,
  last_daily date,
  created_at timestamptz default now()
);

create table friendships (
  id uuid primary key default gen_random_uuid(),
  requester uuid not null references profiles on delete cascade,
  addressee uuid not null references profiles on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at timestamptz default now(),
  unique (requester, addressee), check (requester <> addressee)
);

create table quizzes (
  id uuid primary key default gen_random_uuid(),
  owner uuid references profiles on delete cascade,
  title text not null,
  category text not null check (category in ('football','general','funny','science','history','custom')),
  is_public boolean not null default false,
  created_at timestamptz default now()
);

create table questions (
  id uuid primary key default gen_random_uuid(),
  owner uuid references profiles on delete set null,   -- null = built-in
  category text not null,
  difficulty text not null default 'medium' check (difficulty in ('easy','medium','hard')),
  body text not null constraint questions_body_len check (char_length(body) between 3 and 300),
  options jsonb not null check (jsonb_array_length(options) = 4),
  correct_index smallint not null check (correct_index between 0 and 3)
);

create table quiz_questions (
  quiz_id uuid references quizzes on delete cascade,
  question_id uuid references questions on delete cascade,
  position int not null,
  primary key (quiz_id, question_id)
);

create table rooms (
  id uuid primary key default gen_random_uuid(),
  code char(6) unique not null,
  host uuid not null references profiles,
  category text not null,
  quiz_id uuid references quizzes on delete set null,   -- set => custom-quiz room (friends mode)
  status text not null default 'lobby' check (status in ('lobby','playing','finished')),
  created_at timestamptz default now()
);

create table room_players (
  room_id uuid references rooms on delete cascade,
  player_id uuid references profiles on delete cascade,
  joined_at timestamptz default now(),
  primary key (room_id, player_id)
);

create table matches (
  id uuid primary key default gen_random_uuid(),
  room_id uuid references rooms on delete set null,
  category text not null,
  ranked boolean not null default true,   -- false for custom-quiz matches (no XP / leaderboard)
  kind text not null default 'solo' check (kind in ('solo','room','daily')),
  question_ids uuid[] not null,
  current_index int not null default 0,
  question_started_at timestamptz,
  status text not null default 'playing' check (status in ('playing','finished')),
  created_at timestamptz default now()
);

create table match_players (
  match_id uuid references matches on delete cascade,
  player_id uuid references profiles on delete cascade,
  score int not null default 0,
  correct int not null default 0,
  primary key (match_id, player_id)
);

create table answers (
  match_id uuid references matches on delete cascade,
  player_id uuid references profiles on delete cascade,
  question_index int not null,
  chosen smallint,
  is_correct boolean not null,
  points int not null default 0,
  answered_at timestamptz default now(),
  primary key (match_id, player_id, question_index)   -- blocks duplicate answers
);

create table daily_challenges (
  day date primary key,
  question_ids uuid[] not null check (cardinality(question_ids) = 5)
);

create table daily_completions (
  player_id uuid references profiles on delete cascade,
  day date references daily_challenges,
  score int not null,
  primary key (player_id, day)                         -- once per day, enforced by DB
);

create table achievements (
  code text primary key, title_ar text not null, title_en text not null, xp_reward int default 0
);
create table player_achievements (
  player_id uuid references profiles on delete cascade,
  code text references achievements,
  earned_at timestamptz default now(),
  primary key (player_id, code)
);

-- Indexes
create index on friendships (addressee, status);
create index on room_players (player_id);
create index on match_players (player_id);
create index on answers (match_id, question_index);
create index on questions (category, difficulty);
create index on profiles (xp desc);

-- Auto-create profile on signup
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, username)
  values (new.id, coalesce(new.raw_user_meta_data->>'username', 'player_' || substr(new.id::text, 1, 6)));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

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

-- ===== Row Level Security =====
alter table profiles enable row level security;
alter table friendships enable row level security;
alter table quizzes enable row level security;
alter table questions enable row level security;
alter table quiz_questions enable row level security;
alter table rooms enable row level security;
alter table room_players enable row level security;
alter table matches enable row level security;
alter table match_players enable row level security;
alter table answers enable row level security;
alter table daily_challenges enable row level security;
alter table daily_completions enable row level security;
alter table achievements enable row level security;
alter table player_achievements enable row level security;

create policy profiles_read on profiles for select using (true);
create policy profiles_update on profiles for update using (id = auth.uid()) with check (id = auth.uid());
-- XP/streak are changed only by server functions: block direct edits of those columns
revoke update on profiles from authenticated;
grant update (username, avatar) on profiles to authenticated;

create policy fr_read on friendships for select using (auth.uid() in (requester, addressee));
create policy fr_send on friendships for insert with check (requester = auth.uid() and status = 'pending');
create policy fr_answer on friendships for update using (addressee = auth.uid());
create policy fr_delete on friendships for delete using (auth.uid() in (requester, addressee));

create policy quiz_read on quizzes for select using (is_public or owner = auth.uid());
create policy quiz_write on quizzes for all using (owner = auth.uid()) with check (owner = auth.uid());
create policy qq_read on quiz_questions for select using (
  exists (select 1 from quizzes q where q.id = quiz_id and (q.is_public or q.owner = auth.uid())));
create policy qq_write on quiz_questions for all
  using (exists (select 1 from quizzes q where q.id = quiz_id and q.owner = (select auth.uid())))
  with check (exists (select 1 from quizzes q where q.id = quiz_id and q.owner = (select auth.uid()))
              and exists (select 1 from questions x where x.id = question_id and (x.owner is null or x.owner = (select auth.uid()))));

-- Questions. Built-in bank = owner IS NULL (written only by the project owner via SQL/service role, never by clients).
-- A user's own questions are visible to that user, and to everyone only through a PUBLIC quiz.
-- The answer key (correct_index) is not readable by clients; owners fetch it through my_questions().
create policy q_read on questions for select using (
  owner is null or owner = (select auth.uid())
  or exists (select 1 from quiz_questions qq join quizzes z on z.id = qq.quiz_id
             where qq.question_id = questions.id and z.is_public));
create policy q_insert on questions for insert with check (owner = (select auth.uid()));   -- owner NULL is rejected
create policy q_update on questions for update using (owner = (select auth.uid())) with check (owner = (select auth.uid()));
create policy q_delete on questions for delete using (owner = (select auth.uid()));
revoke all on questions from anon;
revoke select, update on questions from authenticated;
grant select (id, owner, category, difficulty, body, options) on questions to authenticated;
grant insert, delete on questions to authenticated;
grant update (category, difficulty, body, options, correct_index) on questions to authenticated;   -- owner/id are immutable

create policy room_read on rooms for select using (host = (select auth.uid()) or public.is_room_member(id));
create policy rp_read on room_players for select using (public.is_room_member(room_id));
create policy match_read on matches for select using (public.is_match_member(id));
create policy mp_read on match_players for select using (public.is_match_member(match_id));
create policy ans_read on answers for select using (player_id = auth.uid());
create policy daily_read on daily_challenges for select using (true);
create policy dc_read on daily_completions for select using (true);
create policy ach_read on achievements for select using (true);
create policy pa_read on player_achievements for select using (true);
-- No insert/update policies on rooms, room_players, matches, match_players, answers,
-- daily_completions: all writes go through the SECURITY DEFINER functions below.

-- ===== Server-side game logic (all SECURITY DEFINER, search_path = '', schema-qualified) =====
create or replace function public.create_room(p_category text, p_quiz uuid default null)
returns table(room_id uuid, code text)
language plpgsql security definer set search_path = '' as $$
declare v_code text; v_id uuid; v_cat text := p_category;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_quiz is null then
    if v_cat not in ('football','general','funny','science','history') then raise exception 'BAD_CATEGORY'; end if;
  else
    if not exists (select 1 from public.quizzes z where z.id = p_quiz and (z.is_public or z.owner = auth.uid()))
      then raise exception 'QUIZ_NOT_ALLOWED'; end if;
    v_cat := 'custom';
  end if;
  loop   -- rooms.code is UNIQUE over all rows, so never reuse a code, even of a finished room
    v_code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    exit when not exists (select 1 from public.rooms r where r.code = v_code);
  end loop;
  insert into public.rooms (code, host, category, quiz_id) values (v_code, auth.uid(), v_cat, p_quiz) returning id into v_id;
  insert into public.room_players (room_id, player_id) values (v_id, auth.uid());
  return query select v_id, v_code;
end $$;

create or replace function public.join_room(p_code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.rooms;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_code !~ '^[0-9]{6}$' then raise exception 'BAD_CODE'; end if;
  select * into r from public.rooms where code = p_code and status = 'lobby';
  if not found then raise exception 'ROOM_NOT_FOUND'; end if;
  if not public.is_room_member(r.id) and (select count(*) from public.room_players where room_id = r.id) >= 8
    then raise exception 'ROOM_FULL'; end if;
  insert into public.room_players (room_id, player_id) values (r.id, auth.uid()) on conflict do nothing;
  return r.id;
end $$;

-- Public rooms draw ONLY from the built-in bank (owner IS NULL). A room created with a quiz draws only
-- from that quiz (host must own it or it must be public) and its match is marked ranked = false.
create or replace function public.start_match(p_room uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r public.rooms; v_ids uuid[]; v_match uuid;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into r from public.rooms where id = p_room for update;
  if not found or r.host <> auth.uid() then raise exception 'NOT_HOST'; end if;
  if r.status <> 'lobby' then raise exception 'ALREADY_STARTED'; end if;
  if r.quiz_id is not null then
    select array_agg(s.id order by s.pos) into v_ids from (
      select qq.question_id as id, qq.position as pos
      from public.quiz_questions qq join public.quizzes z on z.id = qq.quiz_id
      where qq.quiz_id = r.quiz_id and (z.is_public or z.owner = r.host)
      order by qq.position limit 10) s;
  else
    select array_agg(s.id) into v_ids from (
      select q.id from public.questions q where q.category = r.category and q.owner is null
      order by random() limit 10) s;
  end if;
  if v_ids is null then raise exception 'NO_QUESTIONS'; end if;
  insert into public.matches (room_id, category, kind, question_ids, question_started_at, ranked)
    values (p_room, r.category, 'room', v_ids, now(), r.quiz_id is null) returning id into v_match;
  insert into public.match_players (match_id, player_id)
    select v_match, rp.player_id from public.room_players rp where rp.room_id = p_room;
  update public.rooms set status = 'playing' where id = p_room;
  return v_match;
end $$;

-- Validates the answer on the server: membership, time window, duplicates, scoring
create or replace function public.submit_answer(p_match uuid, p_index int, p_choice int)
returns table(is_correct boolean, points int, correct_index int)
language plpgsql security definer set search_path = '' as $$
declare m public.matches; q public.questions; v_secs numeric; v_ok boolean; v_pts int := 0;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_choice not between 0 and 3 then raise exception 'BAD_CHOICE'; end if;
  select * into m from public.matches where id = p_match and status = 'playing';
  if not found or not exists (select 1 from public.match_players mp where mp.match_id = p_match and mp.player_id = auth.uid())
    then raise exception 'NOT_IN_MATCH'; end if;
  if p_index <> m.current_index then raise exception 'WRONG_QUESTION'; end if;
  select * into q from public.questions where id = m.question_ids[p_index + 1];
  v_secs := extract(epoch from (now() - m.question_started_at));
  v_ok := (v_secs <= 11) and p_choice = q.correct_index;          -- 1s network grace
  if v_ok then v_pts := 100 + greatest(0, round((10 - v_secs) * 10))::int; end if;
  insert into public.answers (match_id, player_id, question_index, chosen, is_correct, points)
    values (p_match, auth.uid(), p_index, p_choice, v_ok, v_pts);   -- PK rejects repeats
  update public.match_players mp set score = mp.score + v_pts, correct = mp.correct + (v_ok)::int
    where mp.match_id = p_match and mp.player_id = auth.uid();
  return query select v_ok, v_pts, q.correct_index::int;
end $$;

-- Owner-only access to own questions INCLUDING the answer key (for the quiz builder / editing)
create or replace function public.my_questions() returns setof public.questions
language sql stable security definer set search_path = '' as $$
  select * from public.questions where owner = (select auth.uid());
$$;

-- Execute privileges (Supabase grants EXECUTE to anon/authenticated by default, so revoke explicitly)
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.create_room(text, uuid), public.join_room(text), public.start_match(uuid),
  public.submit_answer(uuid, int, int), public.my_questions() from public, anon;
grant execute on function public.create_room(text, uuid), public.join_room(text), public.start_match(uuid),
  public.submit_answer(uuid, int, int), public.my_questions() to authenticated;

-- ===== Seed data =====
insert into achievements values
  ('first_win','أول فوز','First Win',50), ('streak_3','٣ أيام متتالية','3-Day Streak',100);

insert into questions (category, difficulty, body, options, correct_index) values
 ('football','easy','من فاز بكأس العالم 2022؟','["الأرجنتين","فرنسا","البرازيل","كرواتيا"]',0),
 ('general','easy','ما عاصمة مصر؟','["الإسكندرية","القاهرة","الجيزة","أسوان"]',1),
 ('science','easy','ما الكوكب الأحمر؟','["الزهرة","المشتري","المريخ","عطارد"]',2),
 ('history','medium','في أي عام بُنيت قناة السويس (افتُتحت)؟','["1859","1869","1879","1899"]',1),
 ('funny','easy','أي حيوان ينام واقفًا؟','["الحصان","القط","الكلب","الأسد"]',0);
