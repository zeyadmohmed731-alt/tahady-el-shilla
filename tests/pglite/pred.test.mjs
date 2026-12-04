import { makeDb } from './setup.mjs'
const db=await makeDb(['DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase4_004_room_get.sql','DATABASE_MIGRATIONS/phase4_005_room_count_10_30.sql','DATABASE_MIGRATIONS/phase6_001_wager_chat.sql','DATABASE_MIGRATIONS/phase7_001_teams.sql','DATABASE_MIGRATIONS/phase7_002_survival.sql','DATABASE_MIGRATIONS/phase7_003_rematch.sql','DATABASE_MIGRATIONS/phase7_004_predict.sql'])
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2','c3000000-0000-0000-0000-0000000000c3','d4000000-0000-0000-0000-0000000000d4']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0; const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const err=async(n,u,sql,p,exp)=>{ try{ await as(u,sql,p); ok(false,n+' (no error)') }catch(e){ ok(e.message.includes(exp),n+' -> '+e.message.slice(0,60)) } }
const room=(await as(U[0],"select * from create_room_v2('football',null,'P','classic',10,'mixed',10)")).rows[0]
await as(U[1],'select join_room($1)',[room.code]); await as(U[2],'select join_room($1)',[room.code])
await err('cannot predict yourself',U[0],'select set_prediction($1,$2)',[room.room_id,U[0]],'SELF_PREDICTION')
await err('outsider cannot predict',U[3],'select set_prediction($1,$2)',[room.room_id,U[0]],'NOT_IN_ROOM')
await err('cannot predict a non-member',U[0],'select set_prediction($1,$2)',[room.room_id,U[3]],'NOT_IN_ROOM')
await err('anon cannot',null,'select set_prediction($1,$2)',[room.room_id,U[0]],'permission denied')
await as(U[0],'select set_prediction($1,$2)',[room.room_id,U[1]]); await as(U[1],'select set_prediction($1,$2)',[room.room_id,U[0]]); await as(U[2],'select set_prediction($1,$2)',[room.room_id,U[1]])
await as(U[2],'select set_prediction($1,$2)',[room.room_id,U[0]])
const rg=async u=>(await as(u,'select room_get($1) r',[room.room_id])).rows[0].r
ok((await rg(U[0])).my_prediction===U[1]&&(await rg(U[2])).my_prediction===U[0],'each player sees only their own pick, change of mind works')
await err('cannot read predictions table directly',U[0],'select * from room_predictions',[],'permission denied')
const mid=(await as(U[0],'select start_match($1) id',[room.room_id])).rows[0].id
await err('cannot predict after start',U[0],'select set_prediction($1,$2)',[room.room_id,U[2]],'ROOM_STARTED')
await sup('update match_players set score=300,correct=3 where match_id=$1 and player_id=$2',[mid,U[0]]); await sup('update match_players set score=100,correct=1 where match_id=$1 and player_id=$2',[mid,U[1]])
await sup('select _mp_finish($1)',[mid])
const x=Object.fromEntries((await sup('select player_id, xp_awarded from match_players where match_id=$1',[mid])).rows.map(r=>[r.player_id,r.xp_awarded]))
// A won. A predicted B (wrong): 30+30=60. B predicted A (right): 10+0+20=30... B placement2 => 10 + 20(second place) + 20
ok(x[U[0]]===3*10+30,'A predicted wrong: no bonus ('+x[U[0]]+')')
ok(x[U[1]]===1*10+20+20,'B predicted right: +20 on top of normal xp ('+x[U[1]]+')')
ok(x[U[2]]===0*10+10+20,'C changed pick to winner A: +20 ('+x[U[2]]+')')
const g=async u=>(await as(u,'select mp_get($1) s',[mid])).rows[0].s
ok((await g(U[1])).prediction_hit===true&&(await g(U[0])).prediction_hit===false,'mp_get reports hit / miss after finish')
console.log(pass+' passed, '+fail+' failed'); process.exit(fail?1:0)
