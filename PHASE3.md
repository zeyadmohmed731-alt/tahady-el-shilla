# Phase 3 – Single Player

## What was added
- Pages: `/solo` (category, difficulty, 5 or 10 questions), `/solo/play/:id` (game), `/solo/result/:id` (results). Links on Dashboard and Nav.
- All game logic is in SQL functions (security definer): `start_solo`, `solo_get`, `solo_begin`, `solo_answer`, `solo_result`.
- Existing auth, profile, dashboard, schema and Phase 2 files are unchanged (only additions to Nav, Dashboard, App, i18n, styles).

## Rules (server side)
- Timer per question: easy 20s, medium 15s, hard 10s. The clock starts on the server (`solo_begin`) and survives a page reload. 1.5s network grace.
- Score for a correct answer: 100 / 150 / 200 by difficulty, plus a speed bonus up to 50% (linear over the time limit). Wrong or late = 0.
- XP: 10 per correct answer, +25 for a perfect match of 5+ questions. Granted once, by the playing -> finished transition on a locked row. Level = 1 + xp/500 (existing schema).
- No repeated questions in a match. Built-in bank only. The chosen difficulty is used first; if the category has fewer questions at that level the rest comes from other levels.
- The answer key is never sent before answering. Clients cannot write to matches, answers or profiles.xp.

## Apply to Supabase (SQL Editor, in this order)
1. `supabase/schema.sql` (fresh project) then `supabase/patch_002_question_selection.sql`.
   Do NOT run `patch_001` on a project created from the current schema.sql: it references `create_room(text)`, which no longer exists, and fails. schema.sql already contains its fixes.
2. `DATABASE_MIGRATIONS/phase3_001_solo_columns.sql`
3. `DATABASE_MIGRATIONS/phase3_002_solo_functions.sql`
4. `DATABASE_MIGRATIONS/phase3_003_seed_questions.sql` (60 Arabic questions, 12 per category; safe to re-run)

## Known limits
- Only 12 built-in questions per category (4 per level). Add more through the SQL editor.
- Solo question texts are sent to the browser together at the start (answers are not). Fine for solo, not a leaderboard-grade anti-cheat.
- Phase 3 results do not appear in a history list yet (Phase 5 profile).
