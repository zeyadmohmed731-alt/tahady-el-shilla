import { useState } from 'react'
import { useI18n } from '../lib/i18n'
import { ShareCard, shareCard } from '../lib/shareImage'
export default function ShareBtn({ card }: { card: ShareCard }) {
  const { t } = useI18n(); const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false)
  const go = async () => { setBusy(true); setMsg(''); try { const r = await shareCard(card); setMsg(r === 'downloaded' ? t('shareSaved') : '') } catch { setMsg(t('shareFail')) } finally { setBusy(false) } }
  return (<div><button className="btn" disabled={busy} onClick={go}>📤 {t('shareResult')}</button>
    <a className="btn sm" href={'https://wa.me/?text=' + encodeURIComponent(card.text)} target="_blank" rel="noopener noreferrer">💬 {t('shareWa')}</a>{msg && <small>{msg}</small>}</div>)
}
