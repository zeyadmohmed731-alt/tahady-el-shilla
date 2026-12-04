import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useI18n } from '../lib/i18n'
import { COUNTS, DIFFS, Cat, Diff, startSolo } from '../lib/solo'
import { useCategories } from '../lib/cats'
import { Spinner } from '../components/Ui'
import { errText } from '../lib/errors'
export default function SoloSetup() {
  const { t } = useI18n(); const nav = useNavigate()
  const { cats, err: cerr, title } = useCategories(); const [cat, setCat] = useState<Cat>('football'); const [diff, setDiff] = useState<Diff>('easy'); const [count, setCount] = useState<number>(5)
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('')
  const start = async () => {
    setBusy(true); setErr('')
    try { nav('/solo/play/' + (await startSolo(cat, diff, count))) } catch (e) { setErr(errText(e, t)); setBusy(false) }
  }
  if (cerr) return <div className="err">{cerr}</div>
  if (!cats) return <Spinner />
  return (<section className="card">
    <h2>{t('solo')}</h2>
    <label>{t('chooseCat')}</label>
    <div className="choices cats">{cats.map(c => <button key={c.code} className={'choice' + (c.code === cat ? ' on' : '')} onClick={() => setCat(c.code)}><span className="big">{c.icon}</span>{title(c)}</button>)}</div>
    <label>{t('chooseDiff')}</label>
    <div className="choices">{DIFFS.map(d => <button key={d} className={'choice' + (d === diff ? ' on' : '')} onClick={() => setDiff(d)}>{t(('diff_' + d) as 'diff_easy')}</button>)}</div>
    <label>{t('qCount')}</label>
    <div className="choices">{COUNTS.map(n => <button key={n} className={'choice' + (n === count ? ' on' : '')} onClick={() => setCount(n)}>{n}</button>)}</div>
    <small className="muted">{t('mixNote')}</small>
    {err && <div className="err">{err}</div>}
    <button className="btn" onClick={start} disabled={busy}>{busy ? t('starting') : '🚀 ' + t('startGame')}</button>
  </section>)
}
