import { useCallback, useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useI18n } from '../lib/i18n'
import { supabase } from '../lib/supabase'
export type N = { id: string; type: string; payload: Record<string, string>; read: boolean; created_at: string }
export default function Notifications() {
  const { t } = useI18n(); const nav = useNavigate(); const [list, setList] = useState<N[] | null>(null)
  const load = useCallback(() => { supabase.from('notifications').select('id,type,payload,read,created_at').order('created_at', { ascending: false }).limit(50).then(({ data }) => setList((data as N[]) || [])) }, [])
  useEffect(() => { load() }, [load])
  const open = async (n: N) => {
    await supabase.from('notifications').update({ read: true }).eq('id', n.id); window.dispatchEvent(new Event('notif-changed'))
    if (n.type === 'room_invite' && n.payload.code) nav('/join/' + n.payload.code)
    else if (n.type.startsWith('friend')) nav('/friends'); else if (n.type === 'match_start' && n.payload.room_id) nav('/room/' + n.payload.room_id); else load()
  }
  const all = async () => { await supabase.from('notifications').update({ read: true }).eq('read', false); window.dispatchEvent(new Event('notif-changed')); load() }
  const del = async (id: string) => { await supabase.from('notifications').delete().eq('id', id); window.dispatchEvent(new Event('notif-changed')); load() }
  const label = (n: N) => (n.payload.from ? n.payload.from + ' ' : '') + t(('n_' + n.type) as 'n_win') + (n.payload.name ? ' ' + n.payload.name : '')
  return (<section className="card"><h2>🔔 {t('notifs')}</h2>
    {list && list.length > 0 && <button className="btn sm" onClick={all}>{t('markAll')}</button>}
    {list && list.length === 0 ? <p>{t('noNotifs')}</p> : <ul className="plist">{(list || []).map(n => <li key={n.id} style={n.read ? { opacity: .6 } : undefined}>
      <span onClick={() => open(n)} style={{ cursor: 'pointer' }}>{n.read ? '' : '● '}{label(n)}</span><button className="btn sm" onClick={() => del(n.id)}>✕</button></li>)}</ul>}
  </section>)
}
