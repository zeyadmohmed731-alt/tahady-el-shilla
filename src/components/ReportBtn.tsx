import { useState } from 'react'
import { useI18n } from '../lib/i18n'
import { reportQuestion } from '../lib/solo'
export default function ReportBtn({ q }: { q: string }) {
  const { t } = useI18n(); const [done, setDone] = useState(false)
  if (done) return <small className="ok">{t('reported')}</small>
  return <button className="btn sm" onClick={async () => { const r = prompt(t('reportWhy')); if (!r || r.trim().length < 2) return; try { await reportQuestion(q, r.trim()); setDone(true) } catch { alert(t('e_default')) } }}>⚑ {t('report')}</button>
}
