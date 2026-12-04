import { useEffect, useState } from 'react'
import { BrowserRouter, Navigate, Outlet, Route, Routes } from 'react-router-dom'
import { AuthProvider, useAuth } from './auth/AuthProvider'
import { I18nProvider, useI18n } from './lib/i18n'
import { configured, secretKey } from './lib/supabase'
import Nav from './components/Nav'
import { Spinner } from './components/Ui'
import AuthPage from './pages/AuthPage'
import Dashboard from './pages/Dashboard'
import Profile from './pages/Profile'
import SoloSetup from './pages/SoloSetup'
import SoloPlay from './pages/SoloPlay'
import SoloResult from './pages/SoloResult'
import Leaderboard from './pages/Leaderboard'
import Friends from './pages/Friends'
import Notifications from './pages/Notifications'
import Admin from './pages/Admin'
import Settings, { applyTheme } from './pages/Settings'
import Intro from './pages/Intro'
import Rooms from './pages/Rooms'
import Lobby from './pages/Lobby'
import MpPlay from './pages/MpPlay'
import JoinByLink from './pages/JoinByLink'
function Protected() {
  const { session, loading } = useAuth(); const [intro, setIntro] = useState(localStorage.getItem('intro_pending') === '1')
  if (loading) return <Spinner />
  if (!session) return <Navigate to="/login" replace />
  if (intro) return <Intro done={() => { localStorage.removeItem('intro_pending'); setIntro(false) }} />
  return <><Nav /><main className="page"><Outlet /></main></>
}
applyTheme()
function Shell() {
  const { t } = useI18n(); const [online, setOnline] = useState(navigator.onLine)
  useEffect(() => { const f = () => setOnline(navigator.onLine); addEventListener('online', f); addEventListener('offline', f)
    return () => { removeEventListener('online', f); removeEventListener('offline', f) } }, [])
  if (!configured) return <div className="center err">{t(secretKey ? 'secretKey' : 'noEnv')}</div>
  return (<>{!online && <div className="offline">{t('offline')}</div>}
    <Routes>
      <Route path="/login" element={<AuthPage mode="login" />} /><Route path="/register" element={<AuthPage mode="register" />} />
      <Route element={<Protected />}><Route path="/dashboard" element={<Dashboard />} /><Route path="/profile" element={<Profile />} />
        <Route path="/leaderboard" element={<Leaderboard />} /><Route path="/friends" element={<Friends />} /><Route path="/notifications" element={<Notifications />} /><Route path="/admin" element={<Admin />} /><Route path="/settings" element={<Settings />} /><Route path="/rooms" element={<Rooms />} /><Route path="/room/:id" element={<Lobby />} /><Route path="/match/:id" element={<MpPlay />} /><Route path="/join/:code" element={<JoinByLink />} />
        <Route path="/solo" element={<SoloSetup />} /><Route path="/solo/play/:id" element={<SoloPlay />} /><Route path="/solo/result/:id" element={<SoloResult />} /></Route>
      <Route path="*" element={<Navigate to="/dashboard" replace />} />
    </Routes></>)
}
export default () => <I18nProvider><BrowserRouter basename={import.meta.env.BASE_URL.replace(/\/$/, '')}><AuthProvider><Shell /></AuthProvider></BrowserRouter></I18nProvider>
