import { useCallback, useEffect, useRef, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useI18n } from '../lib/i18n'
import { Spinner } from '../components/Ui'
import { SoloAnswer, SoloState, answerQuestion, beginQuestion, getSolo } from '../lib/solo'
import { beep } from '../lib/sound'
import ReportBtn from '../components/ReportBtn'
import { errText } from '../lib/errors'
const FEEDBACK_MS = 2500
export default function SoloPlay() {
  const { id = '' } = useParams(); const { t } = useI18n(); const nav = useNavigate()
  const [st, setSt] = useState<SoloState | null>(null); const [idx, setIdx] = useState(0); const [score, setScore] = useState(0)
  const [left, setLeft] = useState(0); const [picked, setPicked] = useState<number | null>(null); const [fb, setFb] = useState<SoloAnswer | null>(null); const [err, setErr] = useState('')
  const deadline = useRef(0); const locked = useRef(true)   // locked = no answer accepted right now (between questions)
  const load = useCallback(async () => {
    try {
      const s = await getSolo(id)
      if (s.status === 'finished') return nav('/solo/result/' + id, { replace: true })
      setSt(s); setIdx(s.current_index); setScore(s.score); setErr('')
    } catch (e) { setErr(errText(e, t)) }
  }, [id, nav, t])
  useEffect(() => { load() }, [load])
  // start the question clock on the server, then count down locally from what the server says is left
  useEffect(() => {
    if (!st) return
    let dead = false; locked.current = true; setPicked(null); setFb(null)
    beginQuestion(id, idx).then(sec => {
      if (dead) return
      deadline.current = performance.now() + sec * 1000; setLeft(sec); locked.current = false
    }).catch(e => !dead && setErr(errText(e, t)))
    return () => { dead = true }
  }, [st, idx, id])   // eslint-disable-line react-hooks/exhaustive-deps
  const submit = useCallback(async (choice: number | null) => {
    if (locked.current || !st) return
    locked.current = true; setPicked(choice)
    try {
      const r = await answerQuestion(id, idx, choice)
      setFb(r); setScore(r.score); beep(r.is_correct)
      setTimeout(() => { if (r.finished) nav('/solo/result/' + id, { replace: true }); else setIdx(i => i + 1) }, FEEDBACK_MS)
    } catch (e) { setErr(errText(e, t)); load() }   // resync with the server (e.g. answer already recorded)
  }, [st, id, idx, nav, load, t])
  useEffect(() => {
    const h = setInterval(() => {
      if (locked.current) return
      const l = Math.max(0, (deadline.current - performance.now()) / 1000); setLeft(l)
      if (l <= 0) submit(null)
    }, 100)
    return () => clearInterval(h)
  }, [submit])
  if (err && !st) return <div className="err">{err}<button className="btn sm" onClick={load}>{t('retry')}</button></div>
  if (!st) return <Spinner />
  const q = st.questions[idx]
  if (!q) return <Spinner />
  const pct = (left / st.time_limit) * 100
  return (<section className="card play">
    <div className="row"><span>{t('question')} {idx + 1} {t('of')} {st.total}</span><b className="score">{t('score')}: {score}</b></div>
    <div className="bar"><i style={{ width: (idx / st.total) * 100 + '%' }} /></div>
    <div className={'timer' + (pct < 30 ? ' low' : '')}><i style={{ width: pct + '%' }} /><span>{Math.ceil(left)}{t('secs')}</span></div>
    <h3 className="qtext">{q.body}</h3>
    <div className="opts">{q.options.map((o, i) => {
      let cls = 'opt'
      if (fb) { if (i === fb.correct_index) cls += ' good'; else if (i === picked) cls += ' bad' } else if (i === picked) cls += ' sel'
      return <button key={i} className={cls} disabled={locked.current || !!fb} onClick={() => submit(i)}><b>{'ABCD'[i]}</b>{o}</button>
    })}</div>
    <div className="fb" aria-live="polite">{fb && (fb.timed_out ? <span className="bad">⏰ {t('timeUp')}</span> : fb.is_correct ? <span className="good">✅ {t('correctWord')} +{fb.points}</span> : <span className="bad">❌ {t('wrongWord')}</span>)}</div>
    {fb?.explanation && <div className="expl">💡 {fb.explanation}</div>}
    {fb && <ReportBtn q={q.id} />}
    {err && <div className="err">{err}</div>}
  </section>)
}
