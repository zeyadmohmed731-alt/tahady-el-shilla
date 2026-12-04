-- Phase 4 / migration 1: shared tables for the whole upgrade. Idempotent. Keeps existing data.
-- Run order: phase3_001..003, then phase4_001, 002, 003, then phase5_001..
begin;

-- hygiene: clients never need TRUNCATE / REFERENCES / TRIGGER, anon needs nothing on tables
revoke truncate, references, trigger on all tables in schema public from anon, authenticated;
revoke all on all tables in schema public from anon;

-- ===== categories (15) =====
create table if not exists public.categories (
  code text primary key, title_ar text not null, title_en text not null, icon text not null default '❓',
  sort int not null default 0, active boolean not null default true);
alter table public.categories enable row level security;
drop policy if exists categories_read on public.categories;
create policy categories_read on public.categories for select to authenticated using (true);
grant select on public.categories to authenticated;
insert into public.categories (code, title_ar, title_en, icon, sort) values
 ('football','كرة القدم','Football','⚽',1), ('general','معلومات عامة','General Knowledge','🌍',2), ('history','التاريخ','History','🏛️',3),
 ('geography','الجغرافيا','Geography','🗺️',4), ('science','العلوم','Science','🔬',5), ('tech','التكنولوجيا والبرمجة','Tech & Coding','💻',6),
 ('math','الرياضيات','Math','🧮',7), ('puzzles','الألغاز والذكاء','Puzzles & Logic','🧩',8), ('movies','الأفلام والأنمي','Movies & Anime','🎬',9),
 ('games','الألعاب الإلكترونية','Video Games','🎮',10), ('arab','الثقافة العربية','Arab Culture','🕌',11), ('animals','الحيوانات والطبيعة','Animals & Nature','🦁',12),
 ('sports','الرياضة','Sports','🏅',13), ('inventions','الاختراعات والاكتشافات','Inventions','💡',14), ('funny','أسئلة مضحكة','Funny','😂',15)
on conflict (code) do nothing;
create or replace function public.is_category(c text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.categories where code = c and active);
$$;
revoke all on function public.is_category(text) from public, anon;
grant execute on function public.is_category(text) to authenticated;

-- ===== questions: explanation, active flag, no duplicates in the built-in bank =====
alter table public.questions add column if not exists explanation text;
alter table public.questions add column if not exists active boolean not null default true;
alter table public.questions add column if not exists source text;
alter table public.questions add column if not exists created_at timestamptz default now();
create unique index if not exists questions_builtin_body_uq on public.questions (md5(body)) where owner is null;
create index if not exists questions_cat_diff_active_idx on public.questions (category, difficulty) where owner is null and active;

-- ===== profiles =====
alter table public.profiles add column if not exists is_admin boolean not null default false;   -- never client-writable (column grants)
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select p.is_admin from public.profiles p where p.id = auth.uid()), false);
$$;
revoke all on function public.is_admin() from public, anon; grant execute on function public.is_admin() to authenticated;

-- ===== XP ledger: the only way XP changes. unique(player, source, ref) = a source can pay out once =====
create table if not exists public.xp_events (
  id bigint generated always as identity primary key,
  player uuid not null references public.profiles on delete cascade,
  amount int not null, source text not null, ref uuid,
  created_at timestamptz not null default now());
create unique index if not exists xp_events_once on public.xp_events (player, source, ref) where ref is not null;
create index if not exists xp_events_player_time on public.xp_events (player, created_at desc);
alter table public.xp_events enable row level security;
drop policy if exists xp_read_own on public.xp_events;
create policy xp_read_own on public.xp_events for select to authenticated using (player = (select auth.uid()));
grant select on public.xp_events to authenticated;

create or replace function public.grant_xp(p_player uuid, p_amount int, p_source text, p_ref uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_id bigint;
begin
  if p_amount is null or p_amount <= 0 then return false; end if;
  insert into public.xp_events (player, amount, source, ref) values (p_player, p_amount, p_source, p_ref)
    on conflict do nothing returning id into v_id;
  if v_id is null then return false; end if;
  update public.profiles set xp = xp + p_amount where id = p_player;
  return true;
end $$;
revoke all on function public.grant_xp(uuid, int, text, uuid) from public, anon, authenticated;

-- ===== notifications =====
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  player uuid not null references public.profiles on delete cascade,
  type text not null, payload jsonb not null default '{}'::jsonb,
  read boolean not null default false, created_at timestamptz not null default now());
create index if not exists notifications_player_idx on public.notifications (player, created_at desc);
alter table public.notifications enable row level security;
drop policy if exists notif_read on public.notifications; drop policy if exists notif_update on public.notifications; drop policy if exists notif_delete on public.notifications;
create policy notif_read on public.notifications for select to authenticated using (player = (select auth.uid()));
create policy notif_update on public.notifications for update to authenticated using (player = (select auth.uid())) with check (player = (select auth.uid()));
create policy notif_delete on public.notifications for delete to authenticated using (player = (select auth.uid()));
revoke all on public.notifications from authenticated;
grant select, delete on public.notifications to authenticated; grant update (read) on public.notifications to authenticated;
create or replace function public.notify(p_player uuid, p_type text, p_payload jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.notifications (player, type, payload) values (p_player, p_type, coalesce(p_payload, '{}'::jsonb));
$$;
revoke all on function public.notify(uuid, text, jsonb) from public, anon, authenticated;

-- ===== question reports =====
create table if not exists public.question_reports (
  id uuid primary key default gen_random_uuid(),
  question uuid not null references public.questions on delete cascade,
  reporter uuid not null references public.profiles on delete cascade,
  reason text not null check (char_length(reason) between 2 and 300),
  status text not null default 'open' check (status in ('open','dismissed','fixed','hidden')),
  created_at timestamptz not null default now(), unique (question, reporter));
alter table public.question_reports enable row level security;
drop policy if exists qr_read_own on public.question_reports;
create policy qr_read_own on public.question_reports for select to authenticated using (reporter = (select auth.uid()));
revoke all on public.question_reports from authenticated; grant select on public.question_reports to authenticated;

-- ===== rooms / matches / match_players: multiplayer columns =====
alter table public.rooms add column if not exists name text;
alter table public.rooms add column if not exists mode text not null default 'classic';
alter table public.rooms add column if not exists question_count int not null default 10;
alter table public.rooms add column if not exists difficulty text not null default 'mixed';
alter table public.rooms add column if not exists time_limit int not null default 15;
alter table public.rooms add column if not exists match_id uuid;
alter table public.rooms drop constraint if exists rooms_status_check;
alter table public.rooms add constraint rooms_status_check check (status in ('lobby','starting','playing','finished'));
alter table public.rooms drop constraint if exists rooms_mode_check;
alter table public.rooms add constraint rooms_mode_check check (mode in ('classic','speed'));
alter table public.rooms drop constraint if exists rooms_qcount_check;
alter table public.rooms add constraint rooms_qcount_check check (question_count between 3 and 20);
alter table public.rooms drop constraint if exists rooms_time_check;
alter table public.rooms add constraint rooms_time_check check (time_limit between 5 and 60);
alter table public.rooms drop constraint if exists rooms_diff_check;
alter table public.rooms add constraint rooms_diff_check check (difficulty in ('mixed','easy','medium','hard'));
alter table public.matches add column if not exists phase text not null default 'question';
alter table public.matches drop constraint if exists matches_phase_check;
alter table public.matches add constraint matches_phase_check check (phase in ('question','reveal'));
alter table public.matches add column if not exists phase_started_at timestamptz;
alter table public.matches add column if not exists mode text not null default 'classic';
alter table public.match_players add column if not exists placement int;
alter table public.match_players add column if not exists answered_index int not null default -1;
alter table public.match_players add column if not exists xp_awarded int not null default 0;
alter table public.matches drop constraint if exists matches_kind_check;
alter table public.matches add constraint matches_kind_check check (kind in ('solo','room','daily'));
create index if not exists rooms_code_idx on public.rooms (code);
create index if not exists match_players_placement_idx on public.match_players (player_id, placement);
create index if not exists matches_finished_idx on public.matches (finished_at) where status = 'finished';

-- realtime (Supabase only; harmless elsewhere)
do $$ declare t text; begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['rooms','room_players','matches','match_players','notifications','friendships'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;
commit;
