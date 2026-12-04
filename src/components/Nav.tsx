import { useCallback, useEffect, useState } from 'react'
import { NavLink, useNavigate } from 'react-router-dom'
import { supabase } from '../lib/supabase'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
export default function Nav() {
  const { t, toggle, lang } = useI18n(); const nav = useNavigate(); const [unread, setUnread] = useState(0); const { profile } = useAuth()
  const out = async () => { await supabase.auth.signOut(); nav('/login') }
  const count = useCallback(() => { supabase.from('notifications').select('id', { count: 'exact', head: true }).eq('read', false).then(({ count }) => setUnread(count || 0)) }, [])
  useEffect(() => { count(); const h = setInterval(count, 15000); addEventListener('notif-changed', count); return () => { clearInterval(h); removeEventListener('notif-changed', count) } }, [count])
  return (<header className="nav">
    <b className="logo">{t('app')}</b>
    <nav><NavLink to="/dashboard">🏠 <span>{t('dashboard')}</span></NavLink><NavLink to="/solo">🎯 <span>{t('solo')}</span></NavLink><NavLink to="/rooms">👥 <span>{t('rooms')}</span></NavLink>
      <NavLink to="/friends">🤝 <span>{t('friends')}</span></NavLink><NavLink to="/leaderboard">🏅 <span>{t('leaderboard')}</span></NavLink>
      <NavLink to="/notifications">🔔{unread > 0 && <b className="badge">{unread}</b>}</NavLink>{profile?.is_admin && <NavLink to="/admin">🛠</NavLink>}<NavLink to="/settings">⚙️</NavLink><NavLink to="/profile">👤 <span>{t('profile')}</span></NavLink></nav>
    <div><button className="btn sm" onClick={toggle}>{lang === 'ar' ? 'EN' : 'عربي'}</button> <button className="btn sm" onClick={out}>{t('logout')}</button></div>
  </header>)
}
