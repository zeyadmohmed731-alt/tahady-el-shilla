import { makeDb } from './setup.mjs'
const db=await makeDb(['DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase4_004_room_get.sql','DATABASE_MIGRATIONS/phase4_005_room_count_10_30.sql','DATABASE_MIGRATIONS/phase6_001_wager_chat.sql','DATABASE_MIGRATIONS/phase7_001_teams.sql','DATABASE_MIGRATIONS/phase7_002_survival.sql','DATABASE_MIGRATIONS/phase7_003_rematch.sql'])
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2','c3000000-0000-0000-0000-0000000000c3','d4000000-0000-0000-0000-0000000000d4']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0; const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const err=async(n,u,sql,p,exp)=>{ try{ await as(u,sql,p); ok(false,n+' (no error)') }catch(e){ ok(e.message.includes(exp),n+' -> '+e.message.slice(0,60)) } }
const room=(await as(U[0],"select * from create_room_v2('football',null,'Rev','speed',12,'hard',20)")).rows[0]
await as(U[1],'select join_room($1)',[room.code]); await as(U[2],'select join_room($1)',[room.code])
const mid=(await as(U[0],'select start_match($1) id',[room.room_id])).rows[0].id
await err('cannot rematch unfinished match',U[0],'select rematch($1)',[mid],'MATCH_NOT_FINISHED')
await sup('select _mp_finish($1)',[mid])
await err('outsider cannot rematch',U[3],'select rematch($1)',[mid],'NOT_IN_MATCH')
await err('anon cannot',null,'select rematch($1)',[mid],'permission denied')
const rid=(await as(U[1],'select rematch($1) id',[mid])).rows[0].id
const nr=(await sup('select * from rooms where id=$1',[rid])).rows[0]
ok(nr.host===U[1]&&nr.mode==='speed'&&nr.question_count===12&&nr.difficulty==='hard'&&nr.time_limit===20&&nr.category==='football'&&nr.status==='lobby','new room: caller is host, same settings')
const inv=(await sup("select player, payload from notifications where type='room_invite'")).rows
ok(inv.length===2&&inv.some(x=>x.player===U[0])&&inv.some(x=>x.player===U[2])&&!inv.some(x=>x.player===U[1]),'the other 2 players got an invite, not the caller')
const rid2=(await as(U[0],'select rematch($1) id',[mid])).rows[0].id
ok(rid2===rid&&(await sup('select count(*)::int c from room_players where room_id=$1',[rid])).rows[0].c===2,'second tap joins the same room (no duplicate room)')
ok((await sup('select count(*)::int c from rooms where rematch_of=$1',[mid])).rows[0].c===1,'exactly one rematch room')
// banned in old room
await sup('insert into room_bans values ($1,$2)',[room.room_id,U[2]]); await err('player kicked from old room cannot rematch',U[2],'select rematch($1)',[mid],'REMOVED_FROM_ROOM')
console.log(pass+' passed, '+fail+' failed'); process.exit(fail?1:0)
