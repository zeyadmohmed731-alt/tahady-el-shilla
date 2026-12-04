-- phase7_007: 7 new badges + weeks/months start in Cairo time
insert into public.achievements (code, title_ar, title_en, xp_reward, icon, desc_ar, desc_en) values
 ('survival_win', 'الناجي', 'Survivor', 75, '🛡️', 'اربح مباراة في وضع البقاء', 'Win a survival match'),
 ('team_win', 'روح الفريق', 'Team spirit', 50, '👥', 'اربح مباراة فرق', 'Win a team match'),
 ('tournament_win', 'بطل البطولة', 'Tournament champion', 150, '👑', 'اربح بطولة من 3 جولات', 'Win a 3-round tournament'),
 ('oracle_3', 'العرّاف', 'The oracle', 100, '🔮', 'توقع الفائز صح 3 مرات', 'Predict the winner correctly 3 times'),
 ('high_roller', 'المقامر', 'High roller', 100, '🎰', 'جاوب صح 5 مرات برهان 10', 'Answer correctly 5 times with a 10 wager'),
 ('friends_3', 'الشلة', 'The squad', 50, '🤝', 'عندك 3 أصدقاء', 'Have 3 friends'),
 ('has_photo', 'صاحب وش', 'Show your face', 20, '📸', 'ارفع صورتك الشخصية', 'Upload a profile photo')
on conflict (code) do nothing;
CREATE OR REPLACE FUNCTION public.check_achievements(p_player uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_games int; v_wins int; v_correct int; v_streak int := 0; v_level int; v_perfect boolean; v_daily int; r record; v_code text; v_surv int; v_team int; v_tour int; v_pred int; v_roll int; v_fr int; v_photo boolean; v_new boolean; v_cnt int;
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
  select count(*) filter (where m.mode = 'survival'), count(*) filter (where m.teams), count(*) filter (where m.rounds = 3) into v_surv, v_team, v_tour
    from public.match_players mp join public.matches m on m.id = mp.match_id
    where mp.player_id = p_player and m.status = 'finished' and m.kind = 'room' and mp.placement = 1 and (select count(*) from public.match_players x where x.match_id = m.id) >= 2;
  select count(*) into v_pred from public.room_predictions pr join public.rooms rm on rm.id = pr.room_id
    join public.match_players w on w.match_id = rm.match_id and w.player_id = pr.predicted and w.placement = 1
    join public.matches mt on mt.id = rm.match_id and mt.status = 'finished' where pr.player_id = p_player;
  select count(*) into v_roll from public.answers a where a.player_id = p_player and a.wager = 10 and a.is_correct;
  select count(*) into v_fr from public.friendships f where f.status = 'accepted' and p_player in (f.requester, f.addressee);
  select coalesce(avatar like 'ph:%', false) into v_photo from public.profiles where id = p_player;
  foreach v_code in array array['survival_win','team_win','tournament_win','oracle_3','high_roller','friends_3','has_photo','first_game','first_win','wins_10','win_streak_3','correct_100','correct_500','games_25','perfect_game','level_5','level_10','streak_3','streak_7'] loop
    if (v_code = 'survival_win' and v_surv >= 1) or (v_code = 'team_win' and v_team >= 1) or (v_code = 'tournament_win' and v_tour >= 1) or (v_code = 'oracle_3' and v_pred >= 3)
       or (v_code = 'high_roller' and v_roll >= 5) or (v_code = 'friends_3' and v_fr >= 3) or (v_code = 'has_photo' and v_photo)
       or (v_code = 'first_game' and v_games >= 1) or (v_code = 'first_win' and v_wins >= 1) or (v_code = 'wins_10' and v_wins >= 10) or (v_code = 'win_streak_3' and v_streak >= 3)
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
end $function$;
CREATE OR REPLACE FUNCTION public._mp_finish(p_match uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.matches; v_xp int; v_n int; v_u record;
begin
  select * into m from public.matches where id = p_match for update;
  if m.status = 'finished' then return; end if;                           -- finish (and XP) happens exactly once
  select count(*) into v_n from public.match_players where match_id = p_match;
  update public.match_players mp set placement = s.pl from (
    select x.player_id, case when m.teams then dense_rank() over (order by x.tscore desc)
                             when m.mode = 'survival' then rank() over (order by coalesce(x.elim, 1000000) desc, x.score desc)
                             else rank() over (order by x.score desc, x.correct desc) end as pl
    from (select player_id, score, correct, elim_index as elim, sum(score) over (partition by team) as tscore from public.match_players where match_id = p_match) x) s
    where mp.match_id = p_match and mp.player_id = s.player_id;
  update public.matches set status = 'finished', finished_at = now() where id = p_match;
  update public.rooms set status = 'finished' where id = m.room_id;
  for v_u in select mp.player_id, mp.placement, mp.correct from public.match_players mp where mp.match_id = p_match loop
    v_xp := 0;
    if m.ranked then   -- unranked (custom quiz) matches never give XP or count for the league
      v_xp := v_u.correct * 10 + case when m.teams then (case when v_u.placement = 1 then 30 else 0 end) when v_n >= 2 and v_u.placement = 1 then 30 when v_n >= 2 and v_u.placement = 2 then 20 when v_n >= 2 and v_u.placement = 3 then 10 else 0 end;
      perform public.grant_xp(v_u.player_id, v_xp, 'match', p_match);
    end if;
    update public.match_players set xp_awarded = v_xp where match_id = p_match and player_id = v_u.player_id;
    if v_u.placement = 1 and v_n >= 2 then perform public.notify(v_u.player_id, 'win', jsonb_build_object('match_id', p_match)); end if;
    perform public.check_achievements(v_u.player_id);
  end loop;
  if m.ranked and v_n >= 2 then   -- winner predictions: +20 XP when the player you picked finished first
    for v_u in select pr.player_id from public.room_predictions pr
               join public.match_players w on w.match_id = p_match and w.player_id = pr.predicted and w.placement = 1
               join public.match_players me on me.match_id = p_match and me.player_id = pr.player_id
               where pr.room_id = m.room_id loop
      perform public.grant_xp(v_u.player_id, 20, 'prediction', p_match);
      update public.match_players set xp_awarded = xp_awarded + 20 where match_id = p_match and player_id = v_u.player_id;
      perform public.check_achievements(v_u.player_id);
    end loop;
  end if;
  update public.matches set xp_awarded = (select coalesce(max(xp_awarded), 0) from public.match_players where match_id = p_match) where id = p_match;
end $function$;
CREATE OR REPLACE FUNCTION public.leaderboard(p_metric text, p_period text, p_friends boolean DEFAULT false, p_limit integer DEFAULT 50)
 RETURNS TABLE(rank bigint, player_id uuid, username text, avatar text, level integer, value bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_since timestamptz;
begin
  if auth.uid() is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_metric not in ('xp','wins') or p_period not in ('week','month','all') then raise exception 'BAD_ARGS'; end if;
  v_since := case p_period when 'week' then date_trunc('week', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo' when 'month' then date_trunc('month', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo' else '-infinity'::timestamptz end;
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
end $function$;

revoke all on function public.check_achievements(uuid), public._mp_finish(uuid) from public, anon, authenticated;
revoke all on function public.leaderboard(text, text, boolean, int) from public, anon;
grant execute on function public.leaderboard(text, text, boolean, int) to authenticated;
