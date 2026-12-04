import InstallApp from '../components/InstallApp'
import { useState } from 'react'
import { useI18n } from '../lib/i18n'
import { beep, soundOn } from '../lib/sound'
import Reminder from '../components/Reminder'
export const applyTheme = () => { document.documentElement.dataset.theme = localStorage.getItem('theme') || 'dark' }
export default function Settings() {
  const { t, lang, toggle } = useI18n(); const [theme, setTheme] = useState(localStorage.getItem('theme') || 'dark'); const [snd, setSnd] = useState(soundOn())
  return (<><section className="card"><h2>⚙️ {t('settings')}</h2><InstallApp />
    <label>{t('theme')}</label><div className="chips">{['dark', 'light'].map(x => <button key={x} className={'chip' + (x === theme ? ' on' : '')} onClick={() => { localStorage.setItem('theme', x); setTheme(x); applyTheme() }}>{t(x === 'dark' ? 'themeDark' : 'themeLight')}</button>)}</div>
    <label>{t('sound')}</label><div className="chips">{[true, false].map(x => <button key={String(x)} className={'chip' + (x === snd ? ' on' : '')} onClick={() => { localStorage.setItem('sound', x ? 'on' : 'off'); setSnd(x); if (x) beep(true) }}>{t(x ? 'on' : 'off')}</button>)}</div>
    <label>Language</label><div className="chips"><button className="chip on" onClick={toggle}>{lang === 'ar' ? 'عربي ⇄ English' : 'English ⇄ عربي'}</button></div></section>
    <section className="card" style={{ marginTop: 14 }}><h2>📖 {t('rules')}</h2><p style={{ lineHeight: 1.9 }}>{t('rulesBody')}</p><Reminder /></section></>)
}
