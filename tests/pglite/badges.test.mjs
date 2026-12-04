import { makeDb } from './setup.mjs'
const db=await makeDb(['DATABASE_MIGRATIONS/phase5_002_seed_bank.sql','DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase4_004_room_get.sql','DATABASE_MIGRATIONS/phase4_005_room_count_10_30.sql','DATABASE_MIGRATIONS/phase6_001_wager_chat.sql','DATABASE_MIGRATIONS/phase7_001_teams.sql','DATABASE_MIGRATIONS/phase7_002_survival.sql','DATABASE_MIGRATIONS/phase7_003_rematch.sql','DATABASE_MIGRATIONS/phase7_004_predict.sql','DATABASE_MIGRATIONS/phase7_005_tournament.sql','DATABASE_MIGRATIONS/phase7_007_badges.sql'])
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2','c3000000-0000-0000-0000-0000000000c3','d4000000-0000-0000-0000-0000000000d4']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0; const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const has=async(u,c)=>(await sup('select count(*)::int n from player_achievements where player_id=$1 and code=$2',[u,c])).rows[0].n===1
ok((await sup("select count(*)::int c from achievements")).rows[0].c===19,'19 badges total (12 old + 7 new)')
const play=async(mode,opts={})=>{ const r=(await as(U[0],`select * from create_room_v2('math',null,'B','${mode}',10,'mixed',10,${opts.rounds||1})`)).rows[0]
  for(const u of U.slice(1,3)) await as(u,'select join_room($1)',[r.code]); if(opts.teams){ await as(U[0],'select set_room_teams($1,true)',[r.room_id]); await as(U[1],'select set_team($1,1)',[r.room_id]); await as(U[0],'select set_team($1,1)',[r.room_id]); await as(U[2],'select set_team($1,2)',[r.room_id]) }
  if(opts.pred) await as(U[1],'select set_prediction($1,$2)',[r.room_id,U[0]])
  const m=(await as(U[0],'select start_match($1) id',[r.room_id])).rows[0].id
  return {m,r} }
const fin=async(m,scores)=>{ for(const [u,s] of Object.entries(scores)) await sup('update match_players set score=$1,correct=1 where match_id=$2 and player_id=$3',[s,m,u]); await sup('select _mp_finish($1)',[m]) }
let x=await play('classic'); await fin(x.m,{[U[0]]:300,[U[1]]:100,[U[2]]:50})
ok(!(await has(U[0],'survival_win'))&&!(await has(U[0],'team_win'))&&!(await has(U[0],'tournament_win')),'plain classic win gives none of the new mode badges')
x=await play('survival'); await sup('update match_players set elim_index=0 where match_id=$1 and player_id<>$2',[x.m,U[0]]); await fin(x.m,{[U[0]]:10,[U[1]]:0,[U[2]]:0})
ok(await has(U[0],'survival_win')&&!(await has(U[1],'survival_win')),'survival win -> badge for winner only')
x=await play('classic',{teams:true}); await fin(x.m,{[U[0]]:100,[U[1]]:100,[U[2]]:50})
ok(await has(U[0],'team_win')&&await has(U[1],'team_win')&&!(await has(U[2],'team_win')),'team win -> badge for winning team only')
x=await play('classic',{rounds:3}); await fin(x.m,{[U[0]]:900,[U[1]]:100,[U[2]]:50})
ok(await has(U[0],'tournament_win')&&!(await has(U[1],'tournament_win')),'tournament win -> badge')
ok(!(await has(U[1],'oracle_3')),'oracle not yet (0 correct predictions)')
// B predicts A (the winner) in 3 matches -> oracle on the third
x=await play('classic',{pred:true}); await fin(x.m,{[U[0]]:500,[U[1]]:100,[U[2]]:50}); x=await play('classic',{pred:true}); await fin(x.m,{[U[0]]:500,[U[1]]:100,[U[2]]:50})
ok(!(await has(U[1],'oracle_3')),'oracle not after 2 right predictions')
x=await play('classic',{pred:true}); await fin(x.m,{[U[0]]:500,[U[1]]:100,[U[2]]:50}); ok(await has(U[1],'oracle_3'),'oracle after the 3rd right prediction (same match end)')
// high roller
const mm=(await sup('select id, question_ids q from matches limit 1')).rows[0]
for(let i=0;i<4;i++) await sup('insert into answers(match_id,player_id,question_index,chosen,is_correct,points,wager) values ($1,$2,$3,0,true,100,10)',[mm.id,U[2],i])
await sup('select check_achievements($1)',[U[2]]); ok(!(await has(U[2],'high_roller')),'high roller not at 4')
await sup('insert into answers(match_id,player_id,question_index,chosen,is_correct,points,wager) values ($1,$2,4,0,true,100,10)',[mm.id,U[2]]); await sup('select check_achievements($1)',[U[2]]); ok(await has(U[2],'high_roller'),'high roller at 5 correct 10-wagers')
// friends
for(const f of [U[1],U[2]]) await sup("insert into friendships(requester,addressee,status) values ($1,$2,'accepted')",[U[3],f]); await sup('select check_achievements($1)',[U[3]]); ok(!(await has(U[3],'friends_3')),'friends not at 2')
await sup("insert into friendships(requester,addressee,status) values ($1,$2,'accepted')",[U[0],U[3]]); await sup('select check_achievements($1)',[U[3]]); ok(await has(U[3],'friends_3'),'friends at 3')
// photo
await sup("update profiles set avatar='ph:x.jpg' where id=$1",[U[3]]); await sup('select check_achievements($1)',[U[3]]); ok(await has(U[3],'has_photo'),'photo badge')
// xp reward granted
ok((await sup('select xp from profiles where id=$1',[U[3]])).rows[0].xp>=70,'badge XP was granted')
// leaderboard week in Cairo time still works
const lb=(await as(U[0],"select * from leaderboard('xp','week',false,10)")).rows; ok(Array.isArray(lb),'leaderboard week runs ('+lb.length+' rows)')
console.log(pass+' passed, '+fail+' failed'); process.exit(fail?1:0)
