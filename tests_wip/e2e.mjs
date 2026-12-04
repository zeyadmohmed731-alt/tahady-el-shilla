import { PGlite } from '@electric-sql/pglite'
import { chromium } from 'playwright-core'
import fs from 'fs'; import http from 'http'; import path from 'path'
const db = new PGlite(); const P='/tmp/p/'; const R=f=>fs.readFileSync(P+f,'utf8')
await db.exec(`create role anon nologin; create role authenticated nologin;
create schema auth; create table auth.users(id uuid primary key, email text, raw_user_meta_data jsonb);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
grant usage on schema auth to anon, authenticated; grant usage on schema public to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;`)
await db.exec(R('supabase/schema.sql').replace('create extension if not exists pgcrypto;',''))
for (const f of ['supabase/patch_002_question_selection.sql','DATABASE_MIGRATIONS/phase3_001_solo_columns.sql','DATABASE_MIGRATIONS/phase3_002_solo_functions.sql','DATABASE_MIGRATIONS/phase3_003_seed_questions.sql']) await db.exec(R(f))
const U='c3000000-0000-0000-0000-0000000000c3'
await db.exec(`insert into auth.users(id,email,raw_user_meta_data) values ('${U}','z@t','{"username":"Zyad"}')`)
const keys=Object.fromEntries((await db.query('select body, correct_index from questions')).rows.map(r=>[r.body,r.correct_index]))
const asUser=async(sql,params)=>{ await db.exec(`reset role; select set_config('request.jwt.claim.sub','${U}',false); set role authenticated;`); return db.query(sql,params) }
const dist=P+'dist'; const mime={'.js':'text/javascript','.html':'text/html','.css':'text/css','.svg':'image/svg+xml','.png':'image/png','.webmanifest':'application/manifest+json'}
const srv=http.createServer((q,s)=>{ let f=path.join(dist,q.url.split('?')[0]); if(!fs.existsSync(f)||fs.statSync(f).isDirectory()) f=dist+'/index.html'; s.setHeader('content-type',mime[path.extname(f)]||'text/plain'); s.end(fs.readFileSync(f)) }).listen(4173)
const b=await chromium.launch({executablePath:'/usr/bin/google-chrome',args:['--no-sandbox']})
const ctx=await b.newContext({viewport:{width:390,height:844},serviceWorkers:'block'}); const page=await ctx.newPage()
const cors={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'*'}
const log=[]; page.on('pageerror',e=>log.push('PAGEERR '+e.message)); page.on('console',m=>m.type()==='error'&&log.push('CONSOLE '+m.text()))
await page.route('**/config.js',r=>r.fulfill({contentType:'text/javascript',body:'window.APP_CONFIG={SUPABASE_URL:"https://fake.supabase.co",SUPABASE_ANON_KEY:"'+'a'.repeat(40)+'"}'}))
await page.route('https://fake.supabase.co/**',async r=>{
  const req=r.request(), url=new URL(req.url())
  if(req.method()==='OPTIONS') return r.fulfill({status:204,headers:cors})
  try{
    if(url.pathname.startsWith('/rest/v1/rpc/')){
      const fn=url.pathname.split('/').pop(), args=JSON.parse(req.postData()||'{}'), ks=Object.keys(args)
      const sql=`select to_jsonb(public.${fn}(${ks.map((k,i)=>k+' => $'+(i+1)).join(',')})) as r`
      const res=await asUser(sql,ks.map(k=>args[k]===null?null:String(args[k])))
      return r.fulfill({contentType:'application/json',headers:cors,body:JSON.stringify(res.rows[0].r)})
    }
    if(url.pathname==='/rest/v1/profiles'){ const res=await asUser('select id,username,avatar,xp,level,streak from profiles where id=$1',[U]); return r.fulfill({contentType:'application/json',headers:cors,body:JSON.stringify(res.rows[0])}) }
    return r.fulfill({status:404,headers:cors,body:'{}'})
  }catch(e){ log.push('API '+req.url()+' '+e.message); return r.fulfill({status:400,contentType:'application/json',headers:cors,body:JSON.stringify({message:e.message.replace(/^.*?:\s*/,'')})}) }
})
const sess={access_token:'x.'+Buffer.from(JSON.stringify({sub:U,role:'authenticated',exp:4102444800})).toString('base64url')+'.y',refresh_token:'r',token_type:'bearer',expires_in:99999,expires_at:4102444800,user:{id:U,aud:'authenticated',role:'authenticated',email:'z@t',app_metadata:{},user_metadata:{},created_at:'2026-01-01'}}
await page.addInitScript(([k,v])=>{ localStorage.setItem(k,v); localStorage.setItem('lang','ar') },['sb-fake-auth-token',JSON.stringify(sess)])
const shot=n=>page.screenshot({path:'/tmp/shots/'+n+'.png'}); fs.mkdirSync('/tmp/shots',{recursive:true})
const ok=(c,n)=>console.log(c?'PASS':'FAIL',n)
await page.goto('http://localhost:4173/dashboard'); await page.waitForSelector('.avatar'); await shot('1-dashboard')
await page.click('a.btn'); await page.waitForSelector('.choices'); await page.click('.cats .choice:nth-child(1)'); await page.click('.choices:nth-of-type(2) .choice:nth-child(3)').catch(()=>{})
await shot('2-setup')
// choose hard + 5 explicitly by text
await page.getByRole('button',{name:'صعب'}).click(); await page.getByRole('button',{name:'5',exact:true}).click()
await page.getByRole('button',{name:/ابدأ اللعب/}).click(); await page.waitForSelector('.qtext')
let expectCorrect=0
for(let i=0;i<5;i++){
  await page.waitForFunction(i=>document.querySelector('.qtext') && document.querySelector('.row span').textContent.includes(' '+(i+1)+' '),i)
  await page.waitForFunction(()=>!document.querySelector('.opt').disabled)
  const body=await page.textContent('.qtext'); const ci=keys[body]; ok(ci!==undefined,'q'+(i+1)+' text known')
  if(i===0) await shot('3-question')
  if(i===3){ await page.waitForSelector('.fb span',{timeout:15000}); ok((await page.textContent('.fb')).includes('انتهى الوقت'),'timeout shown'); await shot('5-timeout') }
  else { const pick = i===2 ? (ci+1)%4 : ci; await page.locator('.opt').nth(pick).click(); await page.waitForSelector('.fb span'); if(i!==2) expectCorrect++
    if(i===0) await shot('4-feedback-correct'); if(i===2){ await shot('4b-feedback-wrong'); ok((await page.textContent('.fb')).includes('خاطئة'),'wrong shown') } }
  await page.waitForTimeout(1700)
}
await page.waitForSelector('.result'); await shot('6-result')
const txt=await page.textContent('.result'); console.log(txt.replace(/\s+/g,' '))
const db1=(await db.query("select xp_awarded from matches where kind='solo'")).rows[0].xp_awarded
ok(db1===30,'xp_awarded 30 in DB (3 correct): '+db1)
await page.waitForTimeout(500); await page.goto('http://localhost:4173/dashboard'); await page.waitForSelector('.avatar')
ok((await page.textContent('.stats')).includes('30'),'dashboard shows 30 xp')
// reload resume test: new game, answer one, reload, should resume at q2
await page.click('a.btn'); await page.getByRole('button',{name:/ابدأ اللعب/}).click(); await page.waitForSelector('.qtext')
await page.waitForFunction(()=>!document.querySelector('.opt').disabled); await page.locator('.opt').first().click(); await page.waitForSelector('.fb span'); await page.waitForTimeout(1800)
await page.reload(); await page.waitForSelector('.qtext'); ok((await page.textContent('.row span')).includes(' 2 '),'reload resumes at question 2')
// desktop shot
await page.setViewportSize({width:1200,height:800}); await shot('7-desktop')
console.log(log.join('\n')||'no console/page errors'); await b.close(); srv.close(); process.exit(0)
