import { PGlite } from '@electric-sql/pglite'
import fs from 'fs'
const db = new PGlite()
const R = f => fs.readFileSync(f,'utf8')
await db.exec(`create role anon nologin; create role authenticated nologin;
create schema auth; create table auth.users(id uuid primary key, email text, raw_user_meta_data jsonb);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
grant usage on schema auth to anon, authenticated; grant usage on schema public to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;`)
const P='/tmp/p/'
await db.exec(R(P+'supabase/schema.sql').replace('create extension if not exists pgcrypto;',''))
for (const f of ['supabase/patch_002_question_selection.sql','DATABASE_MIGRATIONS/phase3_001_solo_columns.sql','DATABASE_MIGRATIONS/phase3_002_solo_functions.sql','DATABASE_MIGRATIONS/phase3_003_seed_questions.sql','DATABASE_MIGRATIONS/phase3_003_seed_questions.sql']) { await db.exec(R(P+f)); console.log('ok',f) }
console.log('questions', (await db.query('select count(*)::int c from questions')).rows[0].c)
const A='a1000000-0000-0000-0000-0000000000a1', B='b2000000-0000-0000-0000-0000000000a2'
await db.exec(`insert into auth.users(id,email) values ('${A}','a@t'),('${B}','b@t')`)
const as = async (u, sql, params) => { await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql, params) }
const fails = async (name, u, sql, params, expect) => { try { await as(u,sql,params); console.log('FAIL(no error)',name) } catch(e){ console.log(e.message.includes(expect)?'PASS':'FAIL', name, '->', e.message) } }
const ok=(c,n)=>console.log(c?'PASS':'FAIL',n)
const cnt = (await as(A,"select start_solo('football','hard',5) as id")).rows[0].id
let g = (await as(A,'select solo_get($1) g',[cnt])).rows[0].g
ok(g.questions.length===5 && !JSON.stringify(g).includes('correct_index'),'start+get: 5 questions, no answer key')
ok(new Set(g.questions.map(q=>q.id)).size===5,'no repeated questions')
await fails('answer before begin',A,'select solo_answer($1,0,1)',[cnt],'NOT_STARTED')
await as(A,'select solo_begin($1,0)',[cnt])
await fails('other user cannot answer',B,'select solo_answer($1,0,1)',[cnt],'NOT_IN_MATCH')
await fails('other user cannot read',B,'select solo_get($1)',[cnt],'NOT_IN_MATCH')
await fails('anon cannot start',null,"select start_solo('football','easy',5)",[],'permission denied')
await fails('bad category',A,"select start_solo('x','easy',5)",[],'BAD_CATEGORY')
await fails('bad count',A,"select start_solo('football','easy',99)",[],'BAD_COUNT')
await fails('wrong index',A,'select solo_answer($1,3,1)',[cnt],'WRONG_QUESTION')
// get real keys as superuser
await db.exec('reset role')
const keys=(await db.query('select q.id, q.correct_index from questions q')).rows; const key=Object.fromEntries(keys.map(k=>[k.id,k.correct_index]))
let last
for (let i=0;i<5;i++){
  if(i>0) await as(A,'select solo_begin($1,$2)',[cnt,i])
  const ci=key[g.questions[i].id]; const choice = i===4? (ci+1)%4 : ci   // 4 right, last wrong
  last=(await as(A,'select solo_answer($1,$2,$3) r',[cnt,i,choice])).rows[0].r
  if(i===0){ ok(last.is_correct && last.points>=200 && last.points<=300,'hard correct points '+last.points); await fails('double answer',A,'select solo_answer($1,0,0)',[cnt],'WRONG_QUESTION') }
}
ok(last.finished && !last.is_correct && last.points===0 && last.correct===4,'finished, last wrong gives 0')
await fails('answer after finish',A,'select solo_answer($1,4,0)',[cnt],'MATCH_FINISHED')
let r=(await as(A,'select solo_result($1) r',[cnt])).rows[0].r
console.log(JSON.stringify(r)); ok(r.xp_awarded===40 && r.xp_total===40 && r.percent===80 && r.wrong===1,'xp 40 awarded once, 80%')
await fails('rerun finish no extra xp (answer rejected)',A,'select solo_answer($1,4,0)',[cnt],'MATCH_FINISHED')
await fails('client cannot edit xp',A,'update profiles set xp=99999 where id=$1',[A],'permission denied')
await fails('client cannot insert answers',A,"insert into answers(match_id,player_id,question_index,is_correct) values ($1,$2,9,true)",[cnt,A],'')
{ const u=await as(A,"update matches set xp_awarded=9999 where id=$1",[cnt]); await db.exec('reset role'); ok(u.affectedRows===0 && (await db.query('select xp_awarded from matches where id=$1',[cnt])).rows[0].xp_awarded===40,'client cannot update matches (0 rows, value intact)') }
// timeout path + perfect bonus + timer expiry
const m2=(await as(B,"select start_solo('science','easy',5) id")).rows[0].id
const g2=(await as(B,'select solo_get($1) g',[m2])).rows[0].g
await db.exec('reset role')
for(let i=0;i<5;i++){ await as(B,'select solo_begin($1,$2)',[m2,i]); if(i===0){ await db.exec("reset role; update matches set question_started_at = now() - interval '30 seconds' where id='"+m2+"'") }
  const ci=key[g2.questions[i].id]; last=(await as(B,'select solo_answer($1,$2,$3) r',[m2,i,ci])).rows[0].r; if(i===0) ok(!last.is_correct&&last.timed_out,'late answer rejected (timeout)') }
r=(await as(B,'select solo_result($1) r',[m2])).rows[0].r; ok(r.correct===4&&r.xp_awarded===40,'timeout counts wrong, xp=40')
await db.exec('reset role')
// perfect bonus
const m3=(await as(B,"select start_solo('general','easy',5) id")).rows[0].id; const g3=(await as(B,'select solo_get($1) g',[m3])).rows[0].g
await db.exec('reset role')
for(let i=0;i<5;i++){ await as(B,'select solo_begin($1,$2)',[m3,i]); last=(await as(B,'select solo_answer($1,$2,$3) r',[m3,i,key[g3.questions[i].id]])).rows[0].r }
r=(await as(B,'select solo_result($1) r',[m3])).rows[0].r; ok(r.xp_awarded===75,'perfect 5/5 = 50+25 xp ('+r.xp_awarded+')')
ok((await as(B,'select xp, level from profiles where id=$1',[B])).rows[0].xp===115,'profile xp accumulated 40+75')
// repeat seed no duplicates
console.log('questions after reseed', (await db.query('select count(*)::int c from questions')).rows[0].c)
