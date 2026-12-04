# TAHADY EL SHILLA V2 — PLAY TOGETHER. WIN TOGETHER.

## Architecture
- **Frontend:** Vite + React + TypeScript, Tailwind (dark navy + neon blue), i18n (ar RTL / en), PWA via vite-plugin-pwa.
- **Backend:** Supabase only: Auth, Postgres + RLS, Realtime, SQL functions (`security definer`).
- **Anti-cheat:** the answer key (`questions.correct_index`) is not readable by clients. `submit_answer` checks time, membership and duplicates, and calculates points on the server.
- **Realtime:** subscribe to `room_players`, `matches` (question index/timer) and `match_players` (live scores).

## Setup
1. Create a Supabase project.
2. Run `supabase/schema.sql` in the SQL Editor.
3. Copy `.env.example` to `.env`:
   ```
   VITE_SUPABASE_URL=your-project-url
   VITE_SUPABASE_ANON_KEY=your-anon-key
   ```
   Never put the service-role key in the frontend.
4. Enable Realtime on `room_players`, `matches`, `match_players`.

## Phases
1. ✅ Database, RLS, server game functions, seed data
2. Frontend shell: theme, i18n, routing, auth pages, profile
3. ✅ Solo game + results (see PHASE3.md, TEST_REPORT.md, DATABASE_MIGRATIONS/)
4. Online rooms and lobby
5. Daily challenge, leaderboard, friends, statistics
6. Custom quiz builder, local multiplayer, PWA, deployment (Vercel/Netlify)

## Still to add in schema (Phase 5)
`advance_question`, `finish_match` (XP and winner), `complete_daily` (streak and bonus), weekly/monthly leaderboard views.
