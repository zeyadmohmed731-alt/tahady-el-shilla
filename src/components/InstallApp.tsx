import { useEffect, useState } from 'react'
import { useI18n } from '../lib/i18n'
type BIP = Event & { prompt: () => Promise<void>; userChoice: Promise<{ outcome: string }> }
declare global { interface Window { __bip?: BIP } }
// Captured as early as possible (main.tsx imports this file) so the browser's one-time install event is not missed.
if (typeof window !== 'undefined') window.addEventListener('beforeinstallprompt', e => { e.preventDefault(); window.__bip = e as BIP; window.dispatchEvent(new Event('bip-ready')) })
export default function InstallApp() {
  const { t } = useI18n(); const [ev, setEv] = useState<BIP | undefined>(window.__bip); const [done, setDone] = useState(false)
  useEffect(() => { const f = () => setEv(window.__bip); window.addEventListener('bip-ready', f)
    const g = () => setDone(true); window.addEventListener('appinstalled', g); return () => { window.removeEventListener('bip-ready', f); window.removeEventListener('appinstalled', g) } }, [])
  const standalone = window.matchMedia('(display-mode: standalone)').matches || (navigator as unknown as { standalone?: boolean }).standalone === true
  if (standalone || done) return null
  const ios = /iphone|ipad|ipod/i.test(navigator.userAgent)
  if (ev) return <button className="btn sm" onClick={async () => { try { await ev.prompt(); await ev.userChoice } catch { /* user closed it */ } window.__bip = undefined; setEv(undefined) }}>📲 {t('installApp')}</button>
  if (ios) return <small>📲 {t('installIos')}</small>
  return null
}
