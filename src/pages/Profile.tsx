import { useEffect, useState } from 'react'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
import { supabase } from '../lib/supabase'
import { uploadPhoto, removePhoto } from '../lib/photo'
import StatsPanel from '../components/StatsPanel'
import Avatar from '../components/Avatar'
import { rpc } from '../lib/api'
import { errText } from '../lib/errors'
import { ErrorBox, Spinner } from '../components/Ui'
type Av = { code: string; name_ar: string; name_en: string; unlock_level: number }
export default function Profile() {
  const { profile, setProfile, error, reload } = useAuth(); const { t, lang } = useI18n()
  const [username, setUsername] = useState(''); const [avatar, setAvatar] = useState('🎮'); const [msg, setMsg] = useState(''); const [ok, setOk] = useState(false); const [busy, setBusy] = useState(false); const [avs, setAvs] = useState<Av[]>([])
  useEffect(() => { supabase.from('avatars').select('code,name_ar,name_en,unlock_level').order('code').then(({ data }) => setAvs((data as Av[]) || [])) }, [])
  useEffect(() => { if (profile) { setUsername(profile.username); setAvatar(profile.avatar) } }, [profile])
  if (error) return <ErrorBox msg={error} retry={reload} />
  if (!profile) return <Spinner />
  const save = async () => {
    setMsg(''); setOk(false)
    if (username.trim().length < 3 || username.trim().length > 20) return setMsg(t('badName'))
    setBusy(true)
    // Clients may update only username/avatar (column grant in schema.sql)
    let { error } = await supabase.from('profiles').update({ username: username.trim() }).eq('id', profile.id)
    if (!error && avatar !== profile.avatar) { try { await rpc('set_avatar', { p_avatar: avatar }) } catch (e) { setBusy(false); return setMsg(errText(e, t)) } }
    setBusy(false)
    if (error) return setMsg(error.code === '23505' ? t('taken') : error.message)
    setProfile({ ...profile, username: username.trim(), avatar }); setOk(true); setMsg(t('saved'))
  }
  return (<><section className="card"><h2>{t('profile')}</h2>
    <label>{t('avatar')}</label><div className="avgrid">{avs.map(a => { const locked = a.unlock_level > profile.level; return <button key={a.code} disabled={locked} title={lang === 'ar' ? a.name_ar : a.name_en} className={'avbtn' + (a.code === avatar ? ' on' : '')} onClick={() => setAvatar(a.code)}><Avatar code={a.code} size={56} />{locked && <small>🔒 {t('unlockAt')} {a.unlock_level}</small>}</button> })}</div>
    <label>{t('photoTitle')}</label><small>{t('photoHint')}</small>
    <div className="chips"><label className="btn sm" style={{ cursor: 'pointer' }}>{t('uploadPhoto')}<input type="file" accept="image/*" hidden onChange={async e => { const f = e.target.files?.[0]; e.target.value = ''; if (!f) return; setMsg(''); setOk(false); setBusy(true)
        try { await uploadPhoto(profile.id, f); setOk(true); setMsg(t('photoSaved')); reload() } catch (er) { setMsg(er instanceof Error && er.message === 'BAD_IMAGE' ? t('badImage') : errText(er, t)) } finally { setBusy(false) } }} /></label>
      {profile.avatar.startsWith('ph:') && <button className="btn sm" onClick={async () => { setBusy(true); try { await removePhoto(profile.id); reload() } catch (er) { setMsg(errText(er, t)) } finally { setBusy(false) } }}>{t('removePhoto')}</button>}</div>
    <label>{t('username')}</label><input value={username} maxLength={20} onChange={e => setUsername(e.target.value)} />
    {msg && <div className={ok ? 'ok' : 'err'}>{msg}</div>}
    <button className="btn" onClick={save} disabled={busy}>{t('save')}</button></section><StatsPanel /></>)
}
