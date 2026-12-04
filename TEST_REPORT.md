# Test report – Phase 3

## Actually run
- `npm install`, `npx tsc --noEmit`, `npm run build`: pass.
- SQL tests (`tests/phase3-db.test.mjs`, PGlite = real PostgreSQL engine in WASM, with a stub of Supabase `auth.uid()` and the `authenticated`/`anon` roles): 22 checks pass. Covers: no answer key in responses, no repeated questions, answer before begin rejected, other user cannot read/answer, anon blocked, bad inputs, duplicate answer rejected, answer after finish rejected, late answer = timeout, XP exact and granted once (40 / 75), profile xp accumulates, client cannot edit xp / insert answers / update matches, seed is re-runnable (no duplicates).
- Browser end-to-end (headless Chrome, 390x844 mobile, Arabic RTL) against that PostgreSQL through a fake API layer: full 5-question hard match with a correct answer, a wrong answer, a real timeout; result screen numbers match the DB (884 points, 3 correct, +30 XP); dashboard XP updates; reload mid-match resumes at the right question. No console or page errors. Screenshots checked.

## Not tested (be honest)
- Real Supabase project: nothing was run against Supabase itself (no project/keys yet). Real Auth (signup/login/email confirm), PostgREST permissions and the real `test_rls.sql` still need a run on the project. The supabase-js to PostgREST path was simulated.
- The existing `supabase/test_rls.sql` was not re-run here.
- Real phones / Safari. Emoji icons looked blank only in the test machine (no emoji font).
- Phases 4 and 5 not started.
