import Reminder from '../components/Reminder'
import { useCallback, useEffect, useRef, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
import { supabase } from '../lib/supabase'
import { MpState, mpAnswer, mpGet, mpTick, rematch } from '../lib/mp'
import { beep } from '../lib/sound'
import ReportBtn from '../components/ReportBtn'
import { errText } from '../lib/errors'
import ShareBtn from '../components/ShareBtn'
import ChatBox from '../components/ChatBox'
import { Spinner } from '../components/Ui'
import Avatar from '../components/Avatar'
export default function MpPlay() {
  const { id = '' } = useParams(); const { t } = useI18n(); const nav = useNavigate(); const { session } = useAuth(); const me = session?.user.id
  const [st, setSt] = useState<MpState | null>(null); const [err, setErr] = useState(''); const [, force] = useState(0)
  const [mine, setMine] = useState<{ q: number; c: number } | null>(null); const [wager, setWager] = useState(0)
  const offset = useRef(0); const busy = useRef(false); const stRef = useRef<MpState | null>(null)
  const load = useCallback(async () => {
    if (busy.current) return; busy.current = true
    try {
      const s = await mpGet(id); offset.current = Date.parse(s.server_now) - Date.now(); stRef.current = s; setSt(s); setErr('')
    } catch (e) { setErr(errText(e, t)) } finally { busy.current = false }
  }, [id, t])
  useEffect(() => { load()
    const ch = supabase.channel('match-' + id)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'matches', filter: 'id=eq.' + id }, load)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'match_players', filter: 'match_id=eq.' + id }, load).subscribe()
    // Clock: every 500ms redraw; when the server clock says the phase is over, ask the server to advance (idempotent), then refresh.
    const h = setInterval(async () => {
      force(n => n + 1); const s = stRef.current
      if (!s || s.status === 'finished') return
      const now = Date.now() + offset.current; const start = Date.parse(s.phase_started_at)
      const roundEnd = !!s.rounds && s.rounds > 1 && !!s.round_size && (s.current_index + 1) % s.round_size === 0 && s.current_index + 1 < s.total
      const end = s.phase === 'question' ? start + s.time_limit * 1000 + 1000 : start + (roundEnd ? 8000 : 4000)
      if (now >= end + 200) { try { await mpTick(id) } catch { /* retried next tick */ } }
      load()
    }, 1000)
    const h2 = setInterval(() => force(n => n + 1), 250)
    return () => { clearInterval(h); clearInterval(h2); supabase.removeChannel(ch) } }, [id, load])
  const revKey = st ? st.id + ':' + st.current_index + ':' + st.phase : ''
  useEffect(() => { setWager(0) }, [st?.current_index])
  useEffect(() => { if (st?.phase === 'reveal' && st.reveal) beep(st.my_choice === st.reveal.correct_index) }, [revKey])   // eslint-disable-line react-hooks/exhaustive-deps
  if (err && !st) return <div className="err">{err}<button className="btn sm" onClick={load}>{t('retry')}</button></div>
  if (!st) return <Spinner />
  const now = Date.now() + offset.current; const start = Date.parse(st.phase_started_at)
  if (st.status === 'finished') return <Results st={st} me={me} />
  if (now < start && st.current_index === 0 && !st.question) return <section className="card center"><p>{t('getReady')}</p><div className="countdown">{Math.max(1, Math.ceil((start - now) / 1000))}</div>
    <ul className="plist">{st.players.map(p => <li key={p.id}><Avatar code={p.avatar} size={36} /><span>{p.username}</span></li>)}</ul></section>
  const q = st.question; if (!q) return <Spinner />
  const reveal = st.phase === 'reveal' ? st.reveal : null
  const left = Math.max(0, (start + st.time_limit * 1000 - now) / 1000)
  const chosen = mine && mine.q === st.current_index ? mine.c : st.my_choice
  const pct = st.phase === 'question' ? (left / st.time_limit) * 100 : 0
  const answered = chosen !== null && chosen !== undefined
  const pick = async (i: number) => {
    if (answered || reveal) return
    setMine({ q: st.current_index, c: i })
    try { await mpAnswer(id, st.current_index, i, wager); load() } catch (e) { setMine(null); setErr(errText(e, t)); load() }
  }
  const myScore = st.players.find(p => p.id === me)?.score ?? 0; const myAlive = st.players.find(p => p.id === me)?.alive !== false
  return (<section className="card play">
    {st.rounds && st.rounds > 1 && st.round_size ? <div className="teamscore"><span>🏆 {t('roundWord')} {Math.floor(st.current_index / st.round_size) + 1} / {st.rounds}</span></div> : null}
    <div className="row"><span>{t('question')} {st.current_index + 1} {t('of')} {st.total}</span><b className="score">{t('score')}: {myScore}</b></div>
    {st.teams && st.team_scores && <div className="teamscore"><span className="t1">{t('team1')}: {st.team_scores['1']}</span><span className="t2">{t('team2')}: {st.team_scores['2']}</span></div>}
    <div className="bar"><i style={{ width: (st.current_index / st.total) * 100 + '%' }} /></div>
    <div className={'timer' + (pct < 30 ? ' low' : '')}><i style={{ width: pct + '%' }} /><span>{reveal ? '' : Math.ceil(left) + t('secs')}</span></div>
    {!myAlive && <div className="err">☠ {t('eliminatedMsg')}</div>}
    <h3 className="qtext">{q.body}</h3>
    {!answered && !reveal && st.mode !== 'survival' && <div><small>{t('wagerHint')}</small><div className="wagers">{Array.from({ length: 11 }, (_, n) => <button key={n} className={'chip' + (n === wager ? ' on' : '')} onClick={() => setWager(n)}>{n === 0 ? t('noWager') : n}</button>)}</div></div>}
    <div className="opts">{q.options.map((o, i) => {
      let cls = 'opt'
      if (reveal) { if (i === reveal.correct_index) cls += ' good'; else if (i === chosen) cls += ' bad' } else if (i === chosen) cls += ' sel'
      return <button key={i} className={cls} disabled={answered || !!reveal || left <= 0 || !myAlive} onClick={() => pick(i)}><b>{'ABCD'[i]}</b>{o}</button>
    })}</div>
    <div className="fb" aria-live="polite">{reveal ? (chosen === reveal.correct_index ? <span className="good">✅ {t('correctWord')}</span> : chosen === null || chosen === undefined ? <span className="bad">⏰ {t('timeUp')}</span> : <span className="bad">❌ {t('wrongWord')}</span>)
      : answered ? <span>🔒 {t('youAnswered')} · {t('waiting')}</span> : null}</div>
    {reveal && st.rounds && st.rounds > 1 && st.round_size && (st.current_index + 1) % st.round_size === 0 && st.current_index + 1 < st.total && st.round_pts && <div className="expl"><b>🏁 {t('roundEnd')} {Math.floor(st.current_index / st.round_size) + 1}</b>
      <ul className="plist compact">{[...st.players].sort((a, b) => b.score - a.score).map(p => <li key={p.id}><span>{p.username}{p.id === me ? ' ★' : ''}</span><small>{t('roundPts')}: {st.round_pts?.[p.id]?.[String(Math.floor(st.current_index / (st.round_size || 1)) + 1)] ?? 0}</small><b>{p.score}</b></li>)}</ul></div>}
    {reveal?.explanation && <div className="expl">💡 {reveal.explanation}</div>}
    {reveal && <ReportBtn q={q.id} />}
    <ul className="plist compact">{st.players.map(p => <li key={p.id}><Avatar code={p.avatar} size={28} /><span>{st.teams ? (p.team === 1 ? '🔴 ' : '🔵 ') : ''}{p.alive === false ? '☠ ' : ''}{p.username}{p.id === me ? ' ★' : ''}</span>
      <small>{!reveal && p.answered ? '✔ ' + t('answered') : ''}</small>{reveal && (() => { const a = reveal.answers.find(x => x.player === p.id); return a?.is_correct ? <b className="good">+{a.points}</b> : <b className="bad">{a ? a.points : 0}</b> })()}<b>{p.score}</b></li>)}</ul>
    {err && <div className="err">{err}</div>}
    <button className="btn sm" onClick={() => nav('/rooms')}>{t('leave')}</button>
    <ChatBox roomId={st.room_id} />
    <Reminder /></section>)
}
function Results({ st, me }: { st: MpState; me?: string }) {
  const { t } = useI18n(); const nav = useNavigate(); const [rerr, setRerr] = useState(''); const [rb, setRb] = useState(false)
  const ps = [...st.players].sort((a, b) => (a.placement ?? 99) - (b.placement ?? 99)); const w = ps[0]; const mePl = ps.find(p => p.id === me)
  return (<section className="card center">
    <h2>🏆 {t('results')}</h2>
    {st.teams && st.team_scores ? <div><h3>{st.team_scores['1'] === st.team_scores['2'] ? t('tie') : t('winnerTeam') + ': ' + t(st.team_scores['1'] > st.team_scores['2'] ? 'team1' : 'team2')}</h3>
      <div className="teamscore"><span className="t1">{t('team1')}: {st.team_scores['1']}</span><span className="t2">{t('team2')}: {st.team_scores['2']}</span></div></div>
      : w && <div><Avatar code={w.avatar} size={80} /><h3>{t('winner')}: {w.username}</h3></div>}
    {mePl && <p>{t('place')} {mePl.placement} · {mePl.correct} {t('correctCount')} · +{mePl.xp} {t('xp')}</p>}
    {st.my_prediction && st.prediction_hit !== null && st.prediction_hit !== undefined && <p>🎯 {st.prediction_hit ? t('predHit') : t('predMiss')}</p>}
    {!st.ranked && <small>{t('noteUnranked')}</small>}
    <ul className="plist">{ps.map(p => <li key={p.id}><b>{p.placement}</b><Avatar code={p.avatar} size={36} /><span>{st.teams ? (p.team === 1 ? '🔴 ' : '🔵 ') : ''}{p.username}{p.id === me ? ' ★' : ''}</span><small>{st.rounds && st.rounds > 1 ? [1, 2, 3].map(r => st.round_pts?.[p.id]?.[String(r)] ?? 0).join(' / ') : p.correct + '/' + st.total}</small><b>{p.score}</b></li>)}</ul>
    <ShareBtn card={{ title: t('shareRoom'), sub: mePl ? t('shareRank') + ' ' + mePl.placement + ' · ' + mePl.correct + '/' + st.total : '', big: String(mePl?.score ?? 0), bigLabel: t('score'), rows: ps.map(p => ({ name: p.username, value: String(p.score), me: p.id === me })), footer: t('shareFooter') + ' · ' + location.host, text: t('shareText') + ' ' + location.origin + import.meta.env.BASE_URL }} />
    <button className="btn" disabled={rb} onClick={async () => { setRb(true); setRerr(''); try { nav('/room/' + await rematch(st.id)) } catch (e) { setRerr(errText(e, t)); setRb(false) } }}>⚔ {t('revenge')}</button><small>{t('revengeHint')}</small>
    {rerr && <div className="err">{rerr}</div>}
    <button className="btn sm" onClick={() => nav('/rooms')}>{t('rematch')}</button>
    <button className="btn sm" onClick={() => nav('/dashboard')}>{t('backDash')}</button><Reminder /></section>)
}
