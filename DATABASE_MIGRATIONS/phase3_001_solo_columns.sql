-- Phase 3 / migration 1: extra columns for solo matches. Idempotent. Keeps all existing data.
begin;
alter table public.matches add column if not exists difficulty text check (difficulty in ('easy','medium','hard'));
alter table public.matches add column if not exists time_limit int not null default 15 check (time_limit between 5 and 60);
alter table public.matches add column if not exists finished_at timestamptz;
alter table public.matches add column if not exists xp_awarded int;       -- NULL until the match is finished; set exactly once
create index if not exists matches_kind_status_idx on public.matches (kind, status);
create index if not exists answers_player_idx on public.answers (player_id);
commit;
