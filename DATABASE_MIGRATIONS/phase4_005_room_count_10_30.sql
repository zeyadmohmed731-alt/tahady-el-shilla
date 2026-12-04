-- Phase 4 / migration 5: host-selectable question count is 10 to 30 (was 3 to 20).
begin;
alter table public.rooms drop constraint if exists rooms_qcount_check;
alter table public.rooms add constraint rooms_qcount_check check (question_count between 10 and 30);
create or replace function public.create_room_v2(p_category text, p_quiz uuid default null, p_name text default null,
  p_mode text default 'classic', p_count int default 10, p_difficulty text default 'mixed', p_time int default 15)
returns table(room_id uuid, code text) language plpgsql security definer set search_path = '' as $$
declare v_code text; v_id uuid; v_cat text := p_category; v_name text;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_mode not in ('classic','speed') then raise exception 'BAD_MODE'; end if;
  if p_count not between 10 and 30 then raise exception 'BAD_COUNT'; end if;
  if p_difficulty not in ('mixed','easy','medium','hard') then raise exception 'BAD_DIFFICULTY'; end if;
  if p_time not between 5 and 60 then raise exception 'BAD_TIME'; end if;
  if p_quiz is null then
    if not public.is_category(v_cat) then raise exception 'BAD_CATEGORY'; end if;
  else
    if not exists (select 1 from public.quizzes z where z.id = p_quiz and (z.is_public or z.owner = auth.uid())) then raise exception 'QUIZ_NOT_ALLOWED'; end if;
    v_cat := 'custom';
  end if;
  v_name := nullif(btrim(coalesce(p_name, '')), '');
  if v_name is null then select 'غرفة ' || p.username into v_name from public.profiles p where p.id = auth.uid(); end if;
  v_name := left(v_name, 40);
  -- at most 3 open rooms per host (stops spam)
  if (select count(*) from public.rooms r where r.host = auth.uid() and r.status in ('lobby','starting','playing')) >= 3 then raise exception 'TOO_MANY_ROOMS'; end if;
  loop
    v_code := lpad((100000 + floor(random() * 900000))::int::text, 6, '0');
    exit when not exists (select 1 from public.rooms r where r.code = v_code);
  end loop;
  insert into public.rooms (code, host, category, quiz_id, name, mode, question_count, difficulty, time_limit)
    values (v_code, auth.uid(), v_cat, p_quiz, v_name, p_mode, p_count, p_difficulty, p_time) returning id into v_id;
  insert into public.room_players (room_id, player_id) values (v_id, auth.uid());
  return query select v_id, v_code;
end $$;

revoke all on function public.create_room_v2(text, uuid, text, text, int, text, int) from public, anon;
grant execute on function public.create_room_v2(text, uuid, text, text, int, text, int) to authenticated;
commit;
