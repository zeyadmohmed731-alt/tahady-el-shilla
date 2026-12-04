import { useEffect, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
import { ErrorBox, Spinner } from '../components/Ui'
import { SoloResult as R, getResult } from '../lib/solo'
import { errText } from '../lib/errors'
import ShareBtn from '../components/ShareBtn'
export default function SoloResult() {
  const { id = '' } = useParams(); const { t } = useI18n(); const nav = useNavigate(); const { reload } = useAuth()
  const [r, setR] = useState<R | null>(null); const [err, setErr] = useState('')
  const load = () => { setErr(''); getResult(id).then(x => { setR(x); reload() }).catch(e => setErr(errText(e, t))) }
  useEffect(load, [id])   // eslint-disable-line react-hooks/exhaustive-deps
  if (err) return <ErrorBox msg={err} retry={load} />
  if (!r) return <Spinner />
  const mm = Math.floor(r.seconds / 60), ss = r.seconds % 60
  return (<section className="card result">
    <h2>{t('results')}</h2>
    {r.correct === r.total && r.total >= 5 && <div className="ok">{t('perfect')}</div>}
    <div className="bigscore">{r.score}<small>{t('score')}</small></div>
    <div className="stats"><div><b className="good">{r.correct}</b>{t('correctCount')}</div><div><b className="bad">{r.wrong}</b>{t('wrongCount')}</div><div><b>{r.percent}%</b>{t('successRate')}</div></div>
    <div className="stats"><div><b>{mm}:{String(ss).padStart(2, '0')}</b>{t('timeTaken')}</div><div><b>+{r.xp_awarded}</b>{t('xpGained')}</div><div><b>{r.level}</b>{t('level')}</div></div>
    <div className="bar"><i style={{ width: (r.xp_in_level / r.xp_per_level) * 100 + '%' }} /></div>
    <small className="muted">{r.xp_per_level - r.xp_in_level} {t('xp')} {t('toNext')}</small>
    <ShareBtn card={{ title: t('shareSolo'), sub: r.correct + ' / ' + r.total + ' · ' + r.percent + '%', big: String(r.score), bigLabel: t('score'), rows: [], footer: t('shareFooter') + ' · ' + location.host, text: t('shareText') + ' ' + location.origin + import.meta.env.BASE_URL }} />
    <button className="btn" onClick={() => nav('/solo')}>🔁 {t('playAgain')}</button>
    <Link className="btn ghost" to="/dashboard">{t('backDash')}</Link>
  </section>)
}
