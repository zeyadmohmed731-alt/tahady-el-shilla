import Reminder from '../components/Reminder'
import { Link } from 'react-router-dom'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
import Avatar from '../components/Avatar'
import InstallApp from '../components/InstallApp'
import { useNavigate } from 'react-router-dom'
import { startDaily } from '../lib/solo'
import { ErrorBox, Spinner } from '../components/Ui'
export default function Dashboard() {
  const { profile, error, reload } = useAuth(); const { t } = useI18n(); const nav = useNavigate()
  if (error) return <ErrorBox msg={error} retry={reload} />
  if (!profile) return <Spinner />
  const pct = ((profile.xp % 500) / 500) * 100   // level = 1 + xp/500 (schema)
  return (<section className="card"><InstallApp />
    <div className="avatar"><Avatar code={profile.avatar} size={72} /></div>
    <h2>{t('welcome')}, {profile.username}</h2>
    <div className="stats"><div><b>{profile.level}</b>{t('level')}</div><div><b>{profile.xp}</b>{t('xp')}</div><div><b>{profile.streak}</b>{t('streak')}</div></div>
    <div className="bar"><i style={{ width: pct + '%' }} /></div>
    <Link className="btn" to="/solo">🎯 {t('solo')}</Link> <button className="btn" onClick={async () => { try { nav('/solo/play/' + await startDaily()) } catch (e) { alert(String(e instanceof Error ? e.message : e)) } }}>📅 {t('daily')}</button> <Link className="btn" to="/rooms">👥 {t('playOnline')}</Link>
    <Reminder /></section>)
}
