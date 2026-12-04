import { makeDb } from './setup.mjs'
const db=await makeDb(); console.log('migrations ok')
const U=['a1000000-0000-0000-0000-0000000000a1','b2000000-0000-0000-0000-0000000000b2','c3000000-0000-0000-0000-0000000000c3','d4000000-0000-0000-0000-0000000000d4']
for(const [i,u] of U.entries()) await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${u}','u${i}@t','{"username":"user${i}"}')`)
const as=async(u,sql,p)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${u||''}',false); set role ${u?'authenticated':'anon'};`); return db.query(sql,p) }
const sup=async(sql,p)=>{ await db.exec('reset role'); return db.query(sql,p) }
let pass=0,fail=0
const ok=(c,n)=>{ c?pass++:fail++; console.log(c?'PASS':'FAIL',n) }
const err=async(n,u,sql,p,exp)=>{ try{ await as(u,sql,p); ok(false,n+' (no error)') }catch(e){ ok(e.message.includes(exp),n+' -> '+e.message.slice(0,70)) } }
const keys=Object.fromEntries((await sup('select id, correct_index from questions')).rows.map(r=>[r.id,r.correct_index]))
// rooms
const room=(await as(U[0],"select * from create_room_v2('football',null,'Test room','classic',5,'mixed',10)")).rows[0]
ok(/^\d{6}$/.test(room.code),'room code 6 digits '+room.code)
await err('anon cannot create',null,"select * from create_room_v2('football')",[],'permission denied')
await err('bad category',U[0],"select * from create_room_v2('nope')",[],'BAD_CATEGORY')
await err('join bad code',U[1],"select join_room('12')",[],'BAD_CODE')
await err('join unknown code',U[1],"select join_room('000000')",[],'ROOM_NOT_FOUND')
await err('start needs players',U[0],'select start_match($1)',[room.room_id],'NEED_PLAYERS')
await as(U[1],'select join_room($1)',[room.code]); ok((await as(U[1],'select join_room($1) id',[room.code])).rows.length===1,'join twice is a no-op')
ok((await as(U[1],'select count(*)::int c from room_players')).rows[0].c===2,'member sees lobby players (no RLS recursion)')
ok((await as(U[2],'select count(*)::int c from rooms')).rows[0].c===0,'outsider sees no rooms')
await err('non-host cannot start',U[1],'select start_match($1)',[room.room_id],'NOT_HOST')
for(const u of [U[2],U[3]]) await as(u,'select join_room($1)',[room.code])
for(let i=4;i<8;i++){ const id=`e${i}000000-0000-0000-0000-0000000000e${i}`; await db.exec(`reset role; insert into auth.users(id,email,raw_user_meta_data) values ('${id}','x${i}@t','{"username":"xx${i}"}')`); await as(id,'select join_room($1)',[room.code]) }
await db.exec('reset role'); await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('f9000000-0000-0000-0000-0000000000f9','late@t','{"username":"late"}')`)
await err('room full at 8','f9000000-0000-0000-0000-0000000000f9','select join_room($1)',[room.code],'ROOM_FULL')
// leave and host transfer
await as(U[2],'select leave_room($1)',[room.room_id]); await as(U[3],'select leave_room($1)',[room.room_id])
for(let i=4;i<8;i++) await as(`e${i}000000-0000-0000-0000-0000000000e${i}`,'select leave_room($1)',[room.room_id])
const mid=(await as(U[0],'select start_match($1) id',[room.room_id])).rows[0].id
ok(!!mid,'host started match with 2 players')
await err('cannot start twice',U[0],'select start_match($1)',[room.room_id],'ALREADY_STARTED')
await err('late join to started room',U[2],'select join_room($1)',[room.code],'ROOM_NOT_FOUND'.length?'ROOM_STARTED':'')
let g=(await as(U[0],'select mp_get($1) g',[mid])).rows[0].g
ok(g.question===null && g.status==='playing','questions hidden during countdown')
await err('answer during countdown',U[0],'select mp_answer($1,0,1)',[mid],'NOT_STARTED')
await err('outsider cannot read match',U[2],'select mp_get($1)',[mid],'NOT_IN_MATCH')
// skip the countdown
await sup("update matches set phase_started_at = now() - interval '1 second' where id=$1",[mid])
g=(await as(U[0],'select mp_get($1) g',[mid])).rows[0].g
ok(g.question && !JSON.stringify(g).includes('correct_index') && g.reveal===null,'question visible, no answer key before reveal')
const order=(await sup('select question_ids from matches where id=$1',[mid])).rows[0].question_ids
for(let q=0;q<5;q++){
  const ci=keys[order[q]]
  await err('wrong index rejected',U[0],'select mp_answer($1,$2,0)',[mid,q+1],'WRONG_QUESTION')
  await err('outsider cannot answer',U[2],'select mp_answer($1,$2,0)',[mid,q],'NOT_IN_MATCH')
  await as(U[0],'select mp_answer($1,$2,$3)',[mid,q,ci])
  if(q===0) await err('no second answer',U[0],'select mp_answer($1,0,0)',[mid],'ALREADY_ANSWERED')
  g=(await as(U[1],'select mp_get($1) g',[mid])).rows[0].g
  if(q===0) ok(g.phase==='question' && g.players.find(p=>p.username==='user0').answered && !g.reveal,'opponent answer visible as "answered" only, no reveal yet')
  await as(U[1],'select mp_answer($1,$2,$3)',[mid,q,q===1?(ci+1)%4:ci])   // user1 gets Q2 wrong
  g=(await as(U[1],'select mp_get($1) g',[mid])).rows[0].g
  ok(g.phase==='reveal' && g.reveal.correct_index===ci,'all answered -> reveal, with answer key (q'+(q+1)+')')
  if(q===0) await err('answer in reveal rejected',U[0],'select mp_answer($1,0,0)',[mid],'WRONG_QUESTION')
  await as(U[0],'select mp_tick($1)',[mid]); g=(await as(U[0],'select mp_get($1) g',[mid])).rows[0].g; ok(g.phase==='reveal','reveal lasts 4s (tick early = no change)')
  await sup("update matches set phase_started_at = now() - interval '5 seconds' where id=$1",[mid]); await as(U[1],'select mp_tick($1)',[mid])
}
g=(await as(U[0],'select mp_get($1) g',[mid])).rows[0].g
ok(g.status==='finished','match finished after last reveal')
const pl=Object.fromEntries(g.players.map(p=>[p.username,p])); console.log(JSON.stringify(g.players.map(p=>[p.username,p.score,p.correct,p.placement,p.xp])))
ok(pl.user0.placement===1 && pl.user1.placement===2 && pl.user0.correct===5 && pl.user1.correct===4,'ranking correct')
ok(pl.user0.xp===5*10+30+0 && pl.user1.xp===4*10+20,'xp: correct*10 + placement bonus')
const xps=(await sup('select p.username, p.xp from profiles p order by 1')).rows; console.log(JSON.stringify(xps.filter(x=>x.xp>0)))
await as(U[0],'select mp_tick($1)',[mid]); await as(U[1],'select mp_tick($1)',[mid])
ok((await sup("select count(*)::int c from xp_events where source='match'")).rows[0].c===2,'xp granted once per player (ticks after finish change nothing)')
ok((await sup("select count(*)::int c from player_achievements where code in ('first_game','first_win')")).rows[0].c===3,'achievements: first_game x2 + first_win x1')
ok((await sup("select count(*)::int c from notifications where type='win'")).rows[0].c===1,'win notification sent')
await err('no answers after finish',U[0],'select mp_answer($1,4,0)',[mid],'MATCH_FINISHED')
// tamper attempts
await err('client cannot write match_players',U[0],"update match_players set score=99999 where match_id=$1",[mid],'')
ok((await sup('select score from match_players where match_id=$1 and player_id=$2',[mid,U[0]])).rows[0].score<5000,'score untouched by direct update attempt')
await err('client cannot insert room_players',U[2],"insert into room_players(room_id,player_id) values ($1,$2)",[room.room_id,U[2]],'')
await err('client cannot change host',U[1],"update rooms set host=$2 where id=$1",[room.room_id,U[1]],'')
ok((await sup('select host from rooms where id=$1',[room.room_id])).rows[0].host===U[0],'host unchanged')
// leaderboard
const lb=(await as(U[0],"select * from leaderboard('xp','all',false,10)")).rows; ok(lb.length===2 && lb[0].username==='user0','leaderboard xp all')
const lw=(await as(U[0],"select * from leaderboard('wins','week',false,10)")).rows; ok(lw.length===1 && lw[0].username==='user0' && Number(lw[0].value)===1,'leaderboard wins week')
// unranked / quiz rooms and daily
// friends
await err('self friend',U[0],"select send_friend_request('user0')",[],'SELF_REQUEST')
await err('unknown user',U[0],"select send_friend_request('ghost')",[],'USER_NOT_FOUND')
ok((await as(U[0],"select send_friend_request('user2') r")).rows[0].r==='sent','friend request sent')
await err('duplicate request',U[0],"select send_friend_request('user2')",[],'ALREADY_SENT')
const fr=(await as(U[2],'select * from list_friends()')).rows; ok(fr.length===1 && fr[0].status==='incoming','recipient sees incoming request')
await err('requester cannot accept own request',U[0],'select respond_friend_request($1,true)',[fr[0].friendship_id],'NOT_FOUND')
await as(U[2],'select respond_friend_request($1,true)',[fr[0].friendship_id]); ok((await as(U[0],'select * from list_friends()')).rows[0].status==='accepted','accepted')
await err('client cannot insert friendships directly',U[0],"insert into friendships(requester,addressee,status) values ($1,$2,'accepted')",[U[0],U[3]],'')
const room2=(await as(U[0],"select * from create_room_v2('science')")).rows[0]
await err('invite non-friend',U[0],'select invite_friend($1,$2)',[room2.room_id,U[3]],'NOT_FRIENDS')
await as(U[0],'select invite_friend($1,$2)',[room2.room_id,U[2]]); ok((await as(U[2],"select count(*)::int c from notifications where type='room_invite'")).rows[0].c===1,'room invite notification')
ok((await as(U[3],"select count(*)::int c from notifications")).rows[0].c===0,'others cannot see notifications')
// avatars
await err('locked avatar',U[0],"select set_avatar('av30')",[],'AVATAR_LOCKED'); await as(U[0],"select set_avatar('av01')",[]); ok((await sup('select avatar from profiles where id=$1',[U[0]])).rows[0].avatar==='av01','free avatar set')
await err('direct avatar update blocked',U[0],"update profiles set avatar='av30' where id=$1",[U[0]],'permission denied')
await sup("update profiles set xp=6000 where id=$1",[U[0]]); await as(U[0],"select set_avatar('av30')",[]); ok(true,'legendary unlocked at level 13')
// admin
await err('non-admin blocked',U[0],'select admin_stats()',[],'NOT_ADMIN')
await sup('update profiles set is_admin=true where id=$1',[U[1]])
await err('is_admin not client-writable',U[0],'update profiles set is_admin=true where id=$1',[U[0]],'permission denied')
const as1=(await as(U[1],'select admin_stats() s')).rows[0].s; ok(as1.players===4+4+1,'admin stats ('+as1.players+' players)')
const imp=(await as(U[1],`select admin_import_questions($1::jsonb) r`,[JSON.stringify([{category:'math',difficulty:'easy',body:'ما ناتج 2+2؟',options:['3','4','5','6'],correct_index:1,explanation:'2+2=4'},{category:'math',difficulty:'easy',body:'ما ناتج 2+2؟',options:['3','4','5','6'],correct_index:1},{category:'zzz',difficulty:'easy',body:'bad cat',options:['a','b','c','d'],correct_index:1}])])).rows[0].r
ok(imp.inserted===1 && imp.duplicates_skipped===1 && imp.errors.length===1,'import: 1 inserted, 1 duplicate, 1 error '+JSON.stringify(imp))
const qid=(await as(U[1],"select id from admin_list_questions('2+2')")).rows[0].id
await as(U[0],'select report_question($1,$2)',[qid,'wrong answer']); ok((await as(U[1],'select * from admin_reports()')).rows.length===1,'report visible to admin')
await err('non-admin cannot list reports',U[0],'select * from admin_reports()',[],'NOT_ADMIN')
await as(U[1],"select admin_resolve_report((select id from admin_reports() limit 1),'hidden')"); ok((await sup('select active from questions where id=$1',[qid])).rows[0].active===false,'report hide -> question inactive')
// daily
const d=(await as(U[2],'select start_daily() id')).rows[0].id; ok(!!d,'daily started'); ok((await as(U[2],'select start_daily() id')).rows[0].id===d,'daily resumes')
const dq=(await sup('select question_ids from matches where id=$1',[d])).rows[0].question_ids
for(let i=0;i<5;i++){ await as(U[2],'select solo_begin($1,$2)',[d,i]); await as(U[2],'select solo_answer($1,$2,$3)',[d,i,keys[dq[i]]]) }
const dr=(await as(U[2],'select solo_result($1) r',[d])).rows[0].r; console.log(JSON.stringify(dr)); ok(dr.streak===1 && dr.xp_awarded===50+25+20+5,'daily result: perfect 50+25 +20 daily +5 streak')
await err('daily only once per day',U[2],'select start_daily()',[],'ALREADY_DONE')
console.log(`\n${pass} passed, ${fail} failed`); process.exit(fail?1:0)
