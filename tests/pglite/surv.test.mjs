import { makeDb } from './setup.mjs'
const db=await makeDb(['DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase4_004_room_get.sql','DATABASE_MIGRATIONS/phase4_005_room_count_10_30.sql','DATABASE_MIGRATIONS/phase6_001_wager_chat.sql','DATABASE_MIGRATIONS/phase7_001_teams.sql','DATABASE_MIGRATIONS/phase7_002_survival.sql'])
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2','c3000000-0000-0000-0000-0000000000c3']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0; const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const err=async(n,u,sql,p,exp)=>{ try{ await as(u,sql,p); ok(false,n+' (no error)') }catch(e){ ok(e.message.includes(exp),n+' -> '+e.message.slice(0,60)) } }
const keys=Object.fromEntries((await sup('select id, correct_index from questions')).rows.map(r=>[r.id,r.correct_index]))
const room=(await as(U[0],"select * from create_room_v2('football',null,'S','survival',10,'mixed',10)")).rows[0]
await err('bad mode still rejected',U[0],"select * from create_room_v2('football',null,'S','xx',10,'mixed',10)",[],'BAD_MODE')
for(const u of U.slice(1)) await as(u,'select join_room($1)',[room.code])
await err('teams not with survival',U[0],'select set_room_teams($1,true)',[room.room_id],'NOT_WITH_SURVIVAL')
const mid=(await as(U[0],'select start_match($1) id',[room.room_id])).rows[0].id
const go=async()=>{ await sup("update matches set phase_started_at=now()-interval '1 second' where id=$1",[mid]) }
const cur=async()=>(await sup('select current_index i, phase, status, question_ids q from matches where id=$1',[mid])).rows[0]
const ans=async(u,right)=>{ const m=await cur(); const c=keys[m.q[m.i]]; return as(u,'select mp_answer($1,$2,$3,0)',[mid,m.i,right?c:(c+1)%4]) }
const next=async()=>{ await sup("update matches set phase_started_at=now()-interval '10 seconds' where id=$1",[mid]); await as(U[0],'select mp_tick($1)',[mid]) }
await go()
// Q1: A right, B wrong, C right -> B out
await ans(U[0],true); await ans(U[1],false); await ans(U[2],true)
let m=await cur(); ok(m.phase==='reveal','all alive answered -> reveal immediately')
let al=(await as(U[0],'select mp_get($1) s',[mid])).rows[0].s.players; const alive=id=>al.find(p=>p.id===id).alive
ok(alive(U[0])&&!alive(U[1])&&alive(U[2]),'wrong answer eliminates only B')
await next(); m=await cur(); ok(m.i===1&&m.phase==='question','continues with 2 alive')
await err('eliminated B cannot answer',U[1],'select mp_answer($1,1,0,0)',[mid],'ELIMINATED')
// Q2: A and C both wrong -> nobody out (nobody got it right)
await ans(U[0],false); await ans(U[2],false); m=await cur(); ok(m.phase==='reveal','reveal after both alive answered (B not waited for)')
al=(await as(U[0],'select mp_get($1) s',[mid])).rows[0].s.players; ok(alive(U[0])&&alive(U[2]),'all-wrong round: nobody eliminated')
await next()
// Q3: A right, C does not answer, timer expires -> C out, one alive -> match ends after reveal
await ans(U[0],true); await sup("update matches set phase_started_at=now()-interval '30 seconds' where id=$1",[mid]); await as(U[0],'select mp_tick($1)',[mid])
m=await cur(); ok(m.phase==='reveal','timeout moves to reveal')
al=(await as(U[0],'select mp_get($1) s',[mid])).rows[0].s.players; ok(alive(U[0])&&!alive(U[2]),'unanswered alive player eliminated on timeout')
await next(); m=await cur(); ok(m.status==='finished','one survivor -> match finished early (round 3 of 10)')
const f=Object.fromEntries((await sup('select player_id, placement, xp_awarded from match_players where match_id=$1',[mid])).rows.map(x=>[x.player_id,x]))
ok(f[U[0]].placement===1&&f[U[2]].placement===2&&f[U[1]].placement===3,'placements: survivor 1st, out in round 3 = 2nd, out in round 1 = 3rd')
ok(f[U[0]].xp_awarded===2*10+30,'winner xp = 10/correct + 30')
// normal room unaffected
const r2=(await as(U[0],"select * from create_room_v2('football',null,'N','classic',10,'mixed',10)")).rows[0]
await as(U[1],'select join_room($1)',[r2.code]); const m2=(await as(U[0],'select start_match($1) id',[r2.room_id])).rows[0].id
await sup("update matches set phase_started_at=now()-interval '1 second' where id=$1",[m2]); const q2=(await sup('select question_ids q from matches where id=$1',[m2])).rows[0].q[0]
await as(U[0],'select mp_answer($1,0,$2,0)',[m2,(keys[q2]+1)%4]); await as(U[1],'select mp_answer($1,0,$2,0)',[m2,(keys[q2]+1)%4])
ok((await sup("select phase from matches where id=$1",[m2])).rows[0].phase==='reveal'&&(await sup('select count(*)::int c from match_players where match_id=$1 and elim_index is not null',[m2])).rows[0].c===0,'classic mode: no eliminations')
console.log(pass+' passed, '+fail+' failed'); process.exit(fail?1:0)
