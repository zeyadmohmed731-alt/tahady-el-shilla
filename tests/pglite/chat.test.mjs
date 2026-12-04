import { makeDb } from './setup.mjs'
const db=await makeDb(['DATABASE_MIGRATIONS/phase4_003_solo_update.sql','DATABASE_MIGRATIONS/phase4_004_room_get.sql','DATABASE_MIGRATIONS/phase4_005_room_count_10_30.sql','DATABASE_MIGRATIONS/phase6_001_wager_chat.sql']); console.log('migrations ok')
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2','c3000000-0000-0000-0000-0000000000c3']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0; const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const err=async(n,u,sql,p,exp)=>{ try{ await as(u,sql,p); ok(false,n+' (no error)') }catch(e){ ok(e.message.includes(exp),n+' -> '+e.message.slice(0,60)) } }
const room=(await as(U[0],"select * from create_room_v2('football',null,'T','classic',10,'mixed',10)")).rows[0]
await as(U[1],'select join_room($1)',[room.code])
const send=(u,t)=>as(u,'select send_room_message($1,$2)',[room.room_id,t])
await send(U[0],'مرحبا يا شلة'); await send(U[1],'hello everyone')
ok((await as(U[1],'select count(*)::int c from room_messages')).rows[0].c===2,'members read chat')
ok((await as(U[2],'select count(*)::int c from room_messages')).rows[0].c===0,'outsider reads nothing')
await err('outsider cannot send',U[2],'select send_room_message($1,$2)',[room.room_id,'hi'],'NOT_IN_ROOM')
await err('anon cannot send',null,'select send_room_message($1,$2)',[room.room_id,'hi'],'permission denied')
await err('empty',U[0],'select send_room_message($1,$2)',[room.room_id,'   '],'EMPTY_MESSAGE')
await err('too long',U[0],'select send_room_message($1,$2)',[room.room_id,'ا'.repeat(201)],'MESSAGE_TOO_LONG')
for (const bad of ['you are a fuck','FUUUCK you','sh1t','يا شرموط','كسمك','يا ابن المتناكة','visit www.x.com','http://a.b']) await err('filter: '+bad,U[0],'select send_room_message($1,$2)',[room.room_id,bad],'BAD_WORDS')
for (const good of ['كسرت الرقم القياسي','class assignment','Scunthorpe vs Essex','زبادي حلو','دي مباراة حلوة']) { try{ await sup('delete from room_messages where player_id=$1',[U[1]]); await send(U[1],good); ok(true,'allowed: '+good) }catch(e){ ok(false,'allowed: '+good+' '+e.message) } }
await sup("delete from room_messages where player_id=$1",[U[1]])
for(let i=0;i<4;i++) await send(U[1],'m'+i); await err('rate limit',U[1],'select send_room_message($1,$2)',[room.room_id,'m5'],'RATE_LIMITED')
await err('non-host cannot mute',U[1],'select mute_player($1,$2,true)',[room.room_id,U[0]],'NOT_HOST')
await err('host cannot mute self',U[0],'select mute_player($1,$2,true)',[room.room_id,U[0]],'SELF_ACTION')
await sup("delete from room_messages where player_id=$1",[U[1]])
await as(U[0],'select mute_player($1,$2,true)',[room.room_id,U[1]]); await err('muted cannot send',U[1],'select send_room_message($1,$2)',[room.room_id,'hi'],'MUTED')
await as(U[0],'select mute_player($1,$2,false)',[room.room_id,U[1]]); await send(U[1],'back'); ok(true,'unmute works')
await err('non-host cannot kick',U[1],'select kick_player($1,$2)',[room.room_id,U[0]],'NOT_HOST')
await as(U[0],'select kick_player($1,$2)',[room.room_id,U[1]])
ok((await as(U[0],'select count(*)::int c from room_players')).rows[0].c===1,'kicked player removed')
await err('kicked cannot rejoin',U[1],'select join_room($1)',[room.code],'REMOVED_FROM_ROOM')
await err('kicked cannot read/send chat',U[1],'select send_room_message($1,$2)',[room.room_id,'x'],'NOT_IN_ROOM')
ok((await as(U[1],'select count(*)::int c from room_messages')).rows[0].c===0,'kicked player reads nothing')
// wager in a real match
await as(U[1],'select 1'); const room2=(await as(U[0],"select * from create_room_v2('football',null,'T2','classic',10,'mixed',10)")).rows[0]
await as(U[2],'select join_room($1)',[room2.code]); const mid=(await as(U[0],'select start_match($1) id',[room2.room_id])).rows[0].id
await sup("update matches set phase_started_at=now()-interval '1 second', question_started_at=now()-interval '1 second' where id=$1",[mid])
const keys=Object.fromEntries((await sup('select id, correct_index from questions')).rows.map(r=>[r.id,r.correct_index]))
const qid=(await sup('select question_ids[1] q from matches where id=$1',[mid])).rows[0].q; const ci=keys[qid]
await err('wager 11 rejected',U[0],'select mp_answer($1,0,$2,11)',[mid,ci],'BAD_WAGER')
await err('wager -1 rejected',U[0],'select mp_answer($1,0,$2,-1)',[mid,ci],'BAD_WAGER')
await as(U[0],'select mp_answer($1,0,$2,10)',[mid,ci]); await as(U[2],'select mp_answer($1,0,$2,10)',[mid,(ci+1)%4])
const rows=(await sup('select player_id, points, wager, is_correct from answers where match_id=$1',[mid])).rows
const a=rows.find(r=>r.player_id===U[0]), c=rows.find(r=>r.player_id===U[2])
ok(a.is_correct&&a.points>=110&&a.points<=160&&a.wager===10,'correct + wager 10 => base+bonus+10 = '+a.points)
ok(!c.is_correct&&c.points===-10,'wrong + wager 10 => -10')
const sc=(await sup('select player_id, score from match_players where match_id=$1',[mid])).rows
ok(sc.find(r=>r.player_id===U[2]).score===0,'score floors at 0 (was 0, lost 10 -> 0)')
console.log(pass+' passed, '+fail+' failed')
