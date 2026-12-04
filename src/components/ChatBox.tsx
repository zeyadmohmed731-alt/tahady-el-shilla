import { useCallback, useEffect, useRef, useState } from 'react'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
import { supabase } from '../lib/supabase'
import { RoomState, kickPlayer, mutePlayer, roomGet, sendMessage } from '../lib/mp'
import { removePhoto } from '../lib/photo'
import { errText } from '../lib/errors'
type Msg = { id: string; player_id: string; username: string; body: string; created_at: string }
// Room chat. Messages are plain text rendered as text (never HTML). The server enforces membership, mute, rate limit, length and the word filter.
export default function ChatBox({ roomId }: { roomId: string }) {
  const { t } = useI18n(); const { session } = useAuth(); const me = session?.user.id
  const [msgs, setMsgs] = useState<Msg[]>([]); const [text, setText] = useState(''); const [err, setErr] = useState(''); const [room, setRoom] = useState<RoomState | null>(null)
  const [mutes, setMutes] = useState<string[]>([]); const [open, setOpen] = useState(true); const [manage, setManage] = useState(false); const end = useRef<HTMLDivElement>(null)
  const load = useCallback(() => {
    supabase.from('room_messages').select('id,player_id,username,body,created_at').eq('room_id', roomId).order('created_at', { ascending: false }).limit(50).then(({ data }) => setMsgs(((data as Msg[]) || []).reverse()))
    supabase.from('room_mutes').select('player_id').eq('room_id', roomId).then(({ data }) => setMutes(((data as { player_id: string }[]) || []).map(x => x.player_id)))
    roomGet(roomId).then(setRoom).catch(() => {})
  }, [roomId])
  useEffect(() => { load()
    const ch = supabase.channel('chat-' + roomId).on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'room_messages', filter: 'room_id=eq.' + roomId }, load)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'room_mutes', filter: 'room_id=eq.' + roomId }, load).subscribe()
    const h = setInterval(load, 4000); return () => { clearInterval(h); supabase.removeChannel(ch) } }, [roomId, load])
  useEffect(() => { end.current?.scrollIntoView({ block: 'nearest' }) }, [msgs.length])
  const send = async () => { const b = text.trim(); if (!b) return; setErr(''); try { await sendMessage(roomId, b); setText(''); load() } catch (e) { setErr(errText(e, t)) } }
  const act = async (f: () => Promise<void>) => { try { await f(); load() } catch (e) { setErr(errText(e, t)) } }
  const isHost = !!room && room.host === me
  return (<div className="chat"><button className="chip" onClick={() => setOpen(o => !o)}>💬 {t('chat')} ({msgs.length})</button>
    {open && <>
      {isHost && <button className="chip" onClick={() => setManage(m => !m)}>⚙ {t('manage')}</button>}
      {isHost && manage && <ul className="plist compact">{room!.players.filter(p => p.id !== me).map(p => <li key={p.id}><span>{p.username}{mutes.includes(p.id) ? ' (' + t('muted') + ')' : ''}</span>
        <button className="btn sm" onClick={() => act(() => mutePlayer(roomId, p.id, !mutes.includes(p.id)))}>{mutes.includes(p.id) ? t('unmute') : t('mute')}</button>
        {p.avatar.startsWith('ph:') && <button className="btn sm" onClick={() => act(() => removePhoto(me!, p.id))}>{t('removePhotoOf')}</button>}
        <button className="btn sm" onClick={() => { if (confirm(t('kick') + ' ' + p.username + '?')) act(() => kickPlayer(roomId, p.id)) }}>{t('kick')}</button></li>)}</ul>}
      <div className="msgs">{msgs.length === 0 ? <small>{t('noMsgs')}</small> : msgs.map(m => <div key={m.id} className={'msg' + (m.player_id === me ? ' mine' : '')}><b>{m.username}</b> {m.body}</div>)}<div ref={end} /></div>
      <div className="chips">{['😂', '🔥', '👏', '😮', '😭', '💪', '🤝'].map(e => <button key={e} className="chip" onClick={() => act(() => sendMessage(roomId, e))}>{e}</button>)}</div>
      <div className="row"><input value={text} maxLength={200} placeholder={t('chatPh')} onChange={e => setText(e.target.value)} onKeyDown={e => e.key === 'Enter' && send()} /><button className="btn sm" onClick={send}>{t('sendMsg')}</button></div>
      {err && <div className="err">{err}</div>}</>}
  </div>)
}
