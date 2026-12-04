import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useI18n } from '../lib/i18n'
import { useCategories } from '../lib/cats'
import { createRoom, joinRoom } from '../lib/mp'
import { errText } from '../lib/errors'
import { Spinner } from '../components/Ui'
export default function Rooms() {
  const { t } = useI18n(); const nav = useNavigate(); const { cats, err: cerr, title } = useCategories()
  const [code, setCode] = useState(''); const [cat, setCat] = useState(''); const [name, setName] = useState(''); const [mode, setMode] = useState('classic')
  const [rounds, setRounds] = useState(1); const [count, setCount] = useState(10); const [diff, setDiff] = useState('mixed'); const [time, setTime] = useState(15); const [err, setErr] = useState(''); const [busy, setBusy] = useState(false)
  if (cerr) return <div className="err">{cerr}</div>
  if (!cats) return <Spinner />
  const sel = cat || cats[0]?.code
  const go = async (f: () => Promise<string>) => { setErr(''); setBusy(true); try { nav('/room/' + await f()) } catch (e) { setErr(errText(e, t)) } finally { setBusy(false) } }
  return (<>
    <section className="card"><h2>⚡ {t('quickPlay')}</h2><small>{t('quickHint')}</small>
      <button className="btn" disabled={busy} onClick={() => go(async () => (await createRoom({ category: cats[Math.floor(Math.random() * cats.length)].code, name: '', mode: 'classic', count: 10, difficulty: 'mixed', time: 15 })).room_id)}>⚡ {t('quickPlay')}</button></section>
    <section className="card" style={{ marginTop: 14 }}><h2>🚪 {t('joinRoom')}</h2>
      <input inputMode="numeric" maxLength={6} placeholder={t('enterCode')} value={code} onChange={e => setCode(e.target.value.replace(/\D/g, ''))} />
      <button className="btn" disabled={busy || code.length !== 6} onClick={() => go(() => joinRoom(code))}>{t('join')}</button></section>
    <section className="card" style={{ marginTop: 14 }}><h2>🎮 {t('createRoom')}</h2>
      <label>{t('roomName')}</label><input maxLength={40} value={name} onChange={e => setName(e.target.value)} />
      <label>{t('chooseCat')}</label><div className="chips">{cats.map(c => <button key={c.code} className={'chip' + (c.code === sel ? ' on' : '')} onClick={() => setCat(c.code)}>{c.icon} {title(c)}</button>)}</div>
      <label>{t('mode')}</label><div className="chips">{['classic', 'speed', 'survival'].map(m => <button key={m} className={'chip' + (m === mode ? ' on' : '')} onClick={() => setMode(m)}>{t(('mode_' + m) as 'mode_classic')}</button>)}</div>
      <small>{mode === 'classic' ? t('modeHintC') : mode === 'speed' ? t('modeHintS') : t('modeHintV')}</small>
      {mode !== 'survival' && <div><label>{t('tournament')}</label><div className="chips">{[1, 3].map(n => <button key={n} className={'chip' + (n === rounds ? ' on' : '')} onClick={() => setRounds(n)}>{t(('rounds' + n) as 'rounds1')}</button>)}</div>{rounds === 3 && <small>{t('tourHint')}</small>}</div>}
      <label>{t('chooseDiff')}</label><div className="chips">{['mixed', 'easy', 'medium', 'hard'].map(d => <button key={d} className={'chip' + (d === diff ? ' on' : '')} onClick={() => setDiff(d)}>{t(('diff_' + d) as 'diff_easy')}</button>)}</div>
      <label>{t('qCount')}{rounds === 3 ? ' (' + t('perRound') + ')' : ''}</label><div className="chips">{[10, 15, 20, 25, 30].map(n => <button key={n} className={'chip' + (n === count ? ' on' : '')} onClick={() => setCount(n)}>{n}</button>)}</div>
      <label>{t('timePerQ')}</label><div className="chips">{[10, 15, 20, 30].map(n => <button key={n} className={'chip' + (n === time ? ' on' : '')} onClick={() => setTime(n)}>{n}</button>)}</div>
      {err && <div className="err">{err}</div>}
      <button className="btn" disabled={busy} onClick={() => go(async () => (await createRoom({ category: sel, name, mode, count, difficulty: diff, time, rounds: mode === 'survival' ? 1 : rounds })).room_id)}>{t('createRoom')}</button></section>
  </>)
}
