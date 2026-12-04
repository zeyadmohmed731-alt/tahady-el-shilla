import { FormEvent, useState } from 'react'
import { Link, Navigate } from 'react-router-dom'
import { supabase } from '../lib/supabase'
import { useI18n } from '../lib/i18n'
import { useAuth } from '../auth/AuthProvider'
export default function AuthPage({ mode }: { mode: 'login' | 'register' }) {
  const { t, toggle, lang } = useI18n(); const { session } = useAuth();
  const [email, setEmail] = useState(''); const [password, setPassword] = useState(''); const [username, setUsername] = useState('')
  const [busy, setBusy] = useState(false); const [msg, setMsg] = useState(''); const [ok, setOk] = useState(false)
  if (session) return <Navigate to="/dashboard" replace />
  const submit = async (e: FormEvent) => {
    e.preventDefault(); setMsg(''); setOk(false)
    if (!navigator.onLine) return setMsg(t('offline'))
    if (mode === 'register') {
      if (username.trim().length < 3 || username.trim().length > 20) return setMsg(t('badName'))
      if (password.length < 6) return setMsg(t('badPass'))
    }
    setBusy(true)
    try {
      if (mode === 'login') {
        const { error } = await supabase.auth.signInWithPassword({ email, password })
        if (error) throw error   // AuthProvider updates the session; the redirect below handles navigation
      } else {
        const { data, error } = await supabase.auth.signUp({ email, password, options: { data: { username: username.trim() } } })
        if (error) throw error
        localStorage.setItem('intro_pending', '1')   // show the welcome screen once, right after signup
        if (!data.session) { setOk(true); setMsg(t('confirm')) }
      }
    } catch (err: any) {
      // The signup trigger fails with a generic DB error when the username is taken (unique constraint)
      setMsg(/database error|unique|duplicate/i.test(err.message) ? t('taken') : err.message || t('err'))
    } finally { setBusy(false) }
  }
  return (<main className="auth"><button className="btn sm lang" onClick={toggle}>{lang === 'ar' ? 'EN' : 'عربي'}</button>
    <form className="card" onSubmit={submit}>
      <h1 className="glow">{t('app')}</h1><p className="tag">{t('tag')}</p>
      {mode === 'register' && <input placeholder={t('username')} value={username} onChange={e => setUsername(e.target.value)} maxLength={20} required />}
      <input type="email" placeholder={t('email')} value={email} onChange={e => setEmail(e.target.value)} required />
      <input type="password" placeholder={t('password')} value={password} onChange={e => setPassword(e.target.value)} required />
      {msg && <div className={ok ? 'ok' : 'err'}>{msg}</div>}
      <button className="btn" disabled={busy}>{busy ? t('loading') : t(mode)}</button>
      <p>{mode === 'login' ? t('noAcc') : t('haveAcc')} <Link to={mode === 'login' ? '/register' : '/login'}>{t(mode === 'login' ? 'register' : 'login')}</Link></p>
    </form></main>)
}
