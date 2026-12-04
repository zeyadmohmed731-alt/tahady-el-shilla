-- patch_002: question selection fix. Apply on a DB that already ran schema.sql / patch_001. Idempotent.
begin;
alter table rooms   add column if not exists quiz_id uuid references quizzes on delete set null;
alter table matches add column if not exists ranked boolean not null default true;
alter table questions drop constraint if exists questions_body_len,
  add constraint questions_body_len check (char_length(body) between 3 and 300);
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, username)
  values (new.id, coalesce(new.raw_user_meta_data->>'username', 'player_' || substr(new.id::text, 1, 6)));
  return new;
end $$;

drop policy if exists q_read on questions;  drop policy if exists q_write on questions;
drop policy if exists q_insert on questions; drop policy if exists q_update on questions; drop policy if exists q_delete on questions;
drop policy if exists qq_write on quiz_questions;
drop function if exists public.create_room(text);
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
create policy qq_write on quiz_questions for all
  using (exists (select 1 from quizzes q where q.id = quiz_id and q.owner = (select auth.uid())))
  with check (exists (select 1 from quizzes q where q.id = quiz_id and q.owner = (select auth.uid()))
              and exists (select 1 from questions x where x.id = question_id and (x.owner is null or x.owner = (select auth.uid()))));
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

commit;
