# Phase 2 — Frontend shell
## Run
1. Run supabase/schema.sql (Phase 1) in the Supabase SQL Editor.
2. Supabase > Authentication: for quick testing, disable "Confirm email" (or confirm via the email link).
3. cp .env.example .env  and fill VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY (anon key only).
4. npm install && npm run build && npm run dev
## Files
package.json, tsconfig.json, vite.config.ts (PWA), index.html, .env.example, public/icon.svg
src/main.tsx, App.tsx (routes + auth guard), styles.css
src/lib/supabase.ts, i18n.tsx (ar RTL / en LTR)
src/auth/AuthProvider.tsx
src/components/Nav.tsx, Ui.tsx
src/pages/AuthPage.tsx (login/register), Dashboard.tsx, Profile.tsx
## Checked against schema.sql
profiles columns id, username(3-20, unique), avatar, xp, level(generated), streak. Clients may only update username/avatar (column grant); reads are open per RLS. Signup passes username via metadata to the handle_new_user trigger.
