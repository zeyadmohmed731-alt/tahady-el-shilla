import { makeDb } from './setup.mjs'
const db=await makeDb(['DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase4_004_room_get.sql','DATABASE_MIGRATIONS/phase4_005_room_count_10_30.sql','DATABASE_MIGRATIONS/phase6_001_wager_chat.sql','DATABASE_MIGRATIONS/phase7_001_teams.sql'])
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2','c3000000-0000-0000-0000-0000000000c3','d4000000-0000-0000-0000-0000000000d4']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0; const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const err=async(n,u,sql,p,exp)=>{ try{ await as(u,sql,p); ok(false,n+' (no error)') }catch(e){ ok(e.message.includes(exp),n+' -> '+e.message.slice(0,60)) } }
const room=(await as(U[0],"select * from create_room_v2('football',null,'T','classic',10,'mixed',10)")).rows[0]
for(const u of U.slice(1)) await as(u,'select join_room($1)',[room.code])
const rg=async u=>(await as(u,'select room_get($1) r',[room.room_id])).rows[0].r
ok((await rg(U[0])).teams===false,'teams off by default')
await err('non-host cannot enable',U[1],'select set_room_teams($1,true)',[room.room_id],'NOT_HOST')
await err('set_team while off',U[1],'select set_team($1,1)',[room.room_id],'TEAMS_OFF')
await as(U[0],'select set_room_teams($1,true)',[room.room_id])
let r=await rg(U[0]); const cnt=t=>r.players.filter(p=>p.team===t).length
ok(r.teams&&cnt(1)===2&&cnt(2)===2,'auto-balanced 2v2')
await as(U[1],'select set_team($1,1)',[room.room_id]); await as(U[2],'select set_team($1,1)',[room.room_id]); await as(U[3],'select set_team($1,1)',[room.room_id]); await as(U[0],'select set_team($1,1)',[room.room_id])
await err('start with everybody on one team',U[0],'select start_match($1)',[room.room_id],'NEED_TEAMS')
await err('bad team',U[1],'select set_team($1,3)',[room.room_id],'BAD_TEAM')
await as(U[2],'select set_team($1,2)',[room.room_id]); await as(U[3],'select set_team($1,2)',[room.room_id])
const mid=(await as(U[0],'select start_match($1) id',[room.room_id])).rows[0].id
const mp=(await sup('select player_id, team from match_players where match_id=$1',[mid])).rows
ok(mp.length===4&&mp.filter(x=>x.team===1).length===2,'match_players copied teams')
await err('cannot change team after start',U[1],'select set_team($1,2)',[room.room_id],'TEAMS_OFF')
await sup("update matches set phase_started_at=now()-interval '1 second' where id=$1",[mid])
// scores: team1 = A 100 + B 50 =150, team2 = C 120 + D 20 = 140 (C has best individual score but team 2 loses)
const sc={[U[0]]:100,[U[1]]:50,[U[2]]:120,[U[3]]:20}
for(const [u,s] of Object.entries(sc)) await sup('update match_players set score=$1, correct=$2 where match_id=$3 and player_id=$4',[s,Math.floor(s/50),mid,u])
const g=(await as(U[0],'select mp_get($1) s',[mid])).rows[0].s
ok(g.teams===true&&g.team_scores['1']===150&&g.team_scores['2']===140,'mp_get team scores 150 vs 140')
ok(g.players.every(p=>p.team===1||p.team===2),'mp_get players carry team')
await sup('select _mp_finish($1)',[mid])
const fin=Object.fromEntries((await sup('select player_id, placement, xp_awarded from match_players where match_id=$1',[mid])).rows.map(x=>[x.player_id,x]))
ok(fin[U[0]].placement===1&&fin[U[1]].placement===1&&fin[U[2]].placement===2&&fin[U[3]].placement===2,'winning team placement 1, other 2 (even though C scored most)')
ok(fin[U[0]].xp_awarded===2*10+30&&fin[U[2]].xp_awarded===2*10+0,'xp: winners +30, losers +0, 10/correct')
// tie
const room2=(await as(U[0],"select * from create_room_v2('football',null,'T2','classic',10,'mixed',10)")).rows[0]
await as(U[1],'select join_room($1)',[room2.code]); await as(U[0],'select set_room_teams($1,true)',[room2.room_id])
const m2=(await as(U[0],'select start_match($1) id',[room2.room_id])).rows[0].id
await sup('update match_players set score=100,correct=1 where match_id=$1',[m2]); await sup('select _mp_finish($1)',[m2])
ok((await sup('select count(*)::int c from match_players where match_id=$1 and placement=1',[m2])).rows[0].c===2,'tied teams share placement 1')
// non-team room unchanged
const room3=(await as(U[0],"select * from create_room_v2('football',null,'T3','classic',10,'mixed',10)")).rows[0]
await as(U[1],'select join_room($1)',[room3.code]); const m3=(await as(U[0],'select start_match($1) id',[room3.room_id])).rows[0].id
await sup('update match_players set score=100 where match_id=$1 and player_id=$2',[m3,U[0]]); await sup('select _mp_finish($1)',[m3])
const f3=(await sup('select player_id, placement, xp_awarded from match_players where match_id=$1',[m3])).rows
ok(f3.find(x=>x.player_id===U[0]).placement===1&&f3.find(x=>x.player_id===U[1]).placement===2&&f3.find(x=>x.player_id===U[1]).xp_awarded===20,'solo-style room unchanged (2nd place +20)')
await err('anon cannot set teams',null,'select set_room_teams($1,true)',[room3.room_id],'permission denied')
console.log(pass+' passed, '+fail+' failed'); process.exit(fail?1:0)
