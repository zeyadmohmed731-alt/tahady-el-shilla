import { useCallback, useEffect, useState } from 'react'
import { useI18n } from '../lib/i18n'
import { rpc } from '../lib/api'
import { errText } from '../lib/errors'
import Avatar from '../components/Avatar'
type F = { friendship_id: string; friend_id: string; username: string; avatar: string; level: number; status: 'accepted' | 'incoming' | 'outgoing' }
export default function Friends() {
  const { t } = useI18n(); const [list, setList] = useState<F[] | null>(null); const [name, setName] = useState(''); const [msg, setMsg] = useState(''); const [bad, setBad] = useState(false)
  const load = useCallback(() => rpc<F[]>('list_friends').then(setList).catch(e => { setBad(true); setMsg(errText(e, t)) }), [t])
  useEffect(() => { load() }, [load])
  const run = async (f: () => Promise<unknown>, ok?: string) => { setMsg(''); try { await f(); setBad(false); if (ok) setMsg(ok); load() } catch (e) { setBad(true); setMsg(errText(e, t)) } }
  const send = () => run(async () => { const r = await rpc<string>('send_friend_request', { p_username: name }); setMsg(r === 'accepted' ? t('nowFriends') : t('reqSent')); setName('') })
  const grp = (s: F['status']) => (list || []).filter(x => x.status === s)
  const Row = ({ f, children }: { f: F; children: React.ReactNode }) => <li><Avatar code={f.avatar} size={40} /><span>{f.username}</span><small>Lv {f.level}</small>{children}</li>
  return (<section className="card"><h2>🤝 {t('friends')}</h2>
    <label>{t('addFriend')}</label><input value={name} maxLength={20} onChange={e => setName(e.target.value)} />
    <button className="btn" disabled={name.trim().length < 3} onClick={send}>{t('sendReq')}</button>
    {msg && <div className={bad ? 'err' : 'ok'}>{msg}</div>}
    {grp('incoming').length > 0 && <><h3>{t('incoming')}</h3><ul className="plist">{grp('incoming').map(f => <Row key={f.friendship_id} f={f}>
      <button className="btn sm" onClick={() => run(() => rpc('respond_friend_request', { p_id: f.friendship_id, p_accept: true }))}>{t('accept')}</button>
      <button className="btn sm" onClick={() => run(() => rpc('respond_friend_request', { p_id: f.friendship_id, p_accept: false }))}>{t('decline')}</button></Row>)}</ul></>}
    <h3>{t('friends')}</h3>
    {list && grp('accepted').length === 0 ? <p>{t('noFriends')}</p> : <ul className="plist">{grp('accepted').map(f => <Row key={f.friendship_id} f={f}>
      <button className="btn sm" onClick={() => run(() => rpc('remove_friend', { p_other: f.friend_id }))}>{t('remove')}</button></Row>)}</ul>}
    {grp('outgoing').length > 0 && <><h3>{t('outgoing')}</h3><ul className="plist">{grp('outgoing').map(f => <Row key={f.friendship_id} f={f}>
      <button className="btn sm" onClick={() => run(() => rpc('remove_friend', { p_other: f.friend_id }))}>{t('decline')}</button></Row>)}</ul></>}
  </section>)
}
