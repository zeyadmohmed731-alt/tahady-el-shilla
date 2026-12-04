import { makeDb } from './setup.mjs'
const db=await makeDb(['DATABASE_MIGRATIONS/phase5_002_seed_bank.sql','DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase4_004_room_get.sql','DATABASE_MIGRATIONS/phase4_005_room_count_10_30.sql','DATABASE_MIGRATIONS/phase6_001_wager_chat.sql','DATABASE_MIGRATIONS/phase7_001_teams.sql','DATABASE_MIGRATIONS/phase7_002_survival.sql','DATABASE_MIGRATIONS/phase7_003_rematch.sql','DATABASE_MIGRATIONS/phase7_004_predict.sql','DATABASE_MIGRATIONS/phase7_005_tournament.sql'])
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0; const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const err=async(n,u,sql,p,exp)=>{ try{ await as(u,sql,p); ok(false,n+' (no error)') }catch(e){ ok(e.message.includes(exp),n+' -> '+e.message.slice(0,60)) } }
ok((await sup("select count(*)::int c from questions where category='math'")).rows[0].c>=30,'bank seeded in test db')
const keys=Object.fromEntries((await sup('select id, correct_index from questions')).rows.map(r=>[r.id,r.correct_index]))
await err('bad rounds',U[0],"select * from create_room_v2('math',null,'T','classic',10,'mixed',10,2)",[],'BAD_ROUNDS')
await err('no survival tournament',U[0],"select * from create_room_v2('math',null,'T','survival',10,'mixed',10,3)",[],'BAD_ROUNDS')
const r0=(await as(U[0],"select * from create_room_v2('inventions',null,'T0','classic',10,'mixed',10,3)")).rows[0]; await as(U[1],'select join_room($1)',[r0.code])
await err('category too small for 3 rounds',U[0],'select start_match($1)',[r0.room_id],'NOT_ENOUGH_QUESTIONS')
const room=(await as(U[0],"select * from create_room_v2('math',null,'T','classic',10,'mixed',10,3)")).rows[0]; await as(U[1],'select join_room($1)',[room.code])
const mid=(await as(U[0],'select start_match($1) id',[room.room_id])).rows[0].id
const m=(await sup('select rounds, cardinality(question_ids) n from matches where id=$1',[mid])).rows[0]
ok(m.rounds===3&&m.n===30,'match has 3 rounds and 30 questions')
await sup("update matches set phase_started_at=now()-interval '1 second' where id=$1",[mid])
const cur=async()=>(await sup('select current_index i, phase, status, question_ids q, phase_started_at from matches where id=$1',[mid])).rows[0]
for(let k=0;k<30;k++){ const c=await cur(); if(c.status==='finished') break
  const ci=keys[c.q[c.i]]
  await as(U[0],'select mp_answer($1,$2,$3,0)',[mid,c.i,ci]); await as(U[1],'select mp_answer($1,$2,$3,0)',[mid,c.i,k<10?ci:(ci+1)%4])
  if(k===9){ const g=(await as(U[0],'select mp_get($1) s',[mid])).rows[0].s
    ok(g.rounds===3&&g.round_size===10&&g.phase==='reveal','round 1 end: reveal at question 10')
    await sup("update matches set phase_started_at=now()-interval '5 seconds' where id=$1",[mid]); await as(U[0],'select mp_tick($1)',[mid])
    ok((await cur()).i===9,'round-end reveal lasts longer than 4s (still on q10 after 5s)') }
  await sup("update matches set phase_started_at=now()-interval '20 seconds' where id=$1",[mid]); await as(U[0],'select mp_tick($1)',[mid]) }
ok((await cur()).status==='finished','match finishes after question 30')
const g=(await as(U[0],'select mp_get($1) s',[mid])).rows[0].s
const rp=g.round_pts
ok(rp[U[0]]['1']>0&&rp[U[0]]['2']>0&&rp[U[0]]['3']>0,'player A has points in all 3 rounds')
ok(rp[U[1]]['1']>0&&(rp[U[1]]['2']??0)<=0&&(rp[U[1]]['3']??0)<=0,'player B scored only in round 1')
ok(g.players.find(p=>p.id===U[0]).placement===1,'A (best total) wins the tournament')
const sc=g.players.find(p=>p.id===U[0]).score, sum=Object.values(rp[U[0]]).reduce((a,b)=>a+b,0)
ok(sc===sum,'running total equals sum of round points ('+sc+')')
const rr=(await as(U[0],'select rematch($1) id',[mid])).rows[0].id
ok((await sup('select rounds from rooms where id=$1',[rr])).rows[0].rounds===3,'revenge keeps 3 rounds')
console.log(pass+' passed, '+fail+' failed'); process.exit(fail?1:0)
