-- phase7_003: one-tap rematch ("revenge") from a finished room match
alter table public.rooms add column if not exists rematch_of uuid references public.matches(id) on delete set null;

create or replace function public.rematch(p_match uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare m public.matches; o public.rooms; r public.rooms; v_code text; v_id uuid; v_me text; v_u record;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select * into m from public.matches where id = p_match and kind = 'room' for update;   -- the lock makes two quick taps share one room
  if not found or not public.is_match_member(p_match) then raise exception 'NOT_IN_MATCH'; end if;
  if m.status <> 'finished' then raise exception 'MATCH_NOT_FINISHED'; end if;
  select * into o from public.rooms where id = m.room_id;
  if exists (select 1 from public.room_bans where room_id = o.id and player_id = auth.uid()) then raise exception 'REMOVED_FROM_ROOM'; end if;
  select * into r from public.rooms where rematch_of = p_match and status = 'lobby';
  if found then
    if not exists (select 1 from public.room_players where room_id = r.id and player_id = auth.uid()) then
      if (select count(*) from public.room_players where room_id = r.id) >= 8 then raise exception 'ROOM_FULL'; end if;
      insert into public.room_players (room_id, player_id) values (r.id, auth.uid()) on conflict do nothing;
    end if;
    return r.id;
  end if;
  if (select count(*) from public.rooms x where x.host = auth.uid() and x.status in ('lobby','starting','playing')) >= 3 then raise exception 'TOO_MANY_ROOMS'; end if;
  loop
    v_code := lpad((100000 + floor(random() * 900000))::int::text, 6, '0');
    exit when not exists (select 1 from public.rooms x where x.code = v_code);
  end loop;
  insert into public.rooms (code, host, category, quiz_id, name, mode, question_count, difficulty, time_limit, rematch_of)
    values (v_code, auth.uid(), o.category, o.quiz_id, o.name, o.mode, o.question_count, o.difficulty, o.time_limit, p_match) returning id into v_id;
  insert into public.room_players (room_id, player_id) values (v_id, auth.uid());
  select username into v_me from public.profiles where id = auth.uid();
  for v_u in select mp.player_id from public.match_players mp where mp.match_id = p_match and mp.player_id <> auth.uid()
             and not exists (select 1 from public.room_bans b where b.room_id = o.id and b.player_id = mp.player_id) loop
    perform public.notify(v_u.player_id, 'room_invite', jsonb_build_object('room_id', v_id, 'code', v_code, 'name', o.name, 'from', v_me));
  end loop;
  return v_id;
end $$;
revoke all on function public.rematch(uuid) from public, anon;
grant execute on function public.rematch(uuid) to authenticated;
