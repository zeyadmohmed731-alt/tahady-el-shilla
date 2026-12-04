# Phase 4: multiplayer rooms (live)
Migrations in order: phase4_001, 002, 003, 004 (room_get), then phase5_001, phase5_002 (question seed). All server-side: clock, scoring, winner, XP.
Tested live with two separate browser sessions (Playwright, real Supabase): create room, join by invite link, lobby sync, start, 10 questions, reveal, results, XP.
NOT tested: real phones, 3+ players, disconnect/reconnect mid-match, speed mode, Realtime-only (a 3s/1s refresh runs as a safety net).
Not built yet: Presence indicators, friends, leaderboard page, notifications, admin UI, daily entry, settings, rules, Survival/Team/Tournament.
