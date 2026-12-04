import { PGlite } from '@electric-sql/pglite'
import fs from 'fs'
export const P='/tmp/p/'
export const R=f=>fs.readFileSync(P+f,'utf8')
export const FILES=['supabase/patch_002_question_selection.sql','DATABASE_MIGRATIONS/phase3_001_solo_columns.sql','DATABASE_MIGRATIONS/phase3_002_solo_functions.sql','DATABASE_MIGRATIONS/phase3_003_seed_questions.sql',
 'DATABASE_MIGRATIONS/phase4_001_core_tables.sql','DATABASE_MIGRATIONS/phase4_002_multiplayer.sql','DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase5_001_social_rewards.sql']
export async function makeDb(extra=[]){
  const db=new PGlite()
  await db.exec(`create role anon nologin; create role authenticated nologin;
create schema auth; create table auth.users(id uuid primary key, email text, raw_user_meta_data jsonb);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
grant usage on schema auth to anon, authenticated; grant usage on schema public to anon, authenticated;`)
  await db.exec(R('supabase/schema.sql').replace('create extension if not exists pgcrypto;',''))
  // emulate the live project: only what the publish step granted (no default privileges)
  await db.exec(`grant select on all tables in schema public to authenticated; grant insert, delete on questions, quizzes, quiz_questions to authenticated;`)
  for(const f of [...FILES,...extra]){ try{ await db.exec(R(f)) }catch(e){ console.log('MIGRATION FAIL',f,e.message); throw e } }
  return db
}
