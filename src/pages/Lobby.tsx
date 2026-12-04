import Reminder from '../components/Reminder'
import { useCallback, useEffect, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
import { useCategories } from '../lib/cats'
import { supabase } from '../lib/supabase'
import { RoomState, leaveRoom, roomGet, setPrediction, setRoomTeams, setTeam, startMatch } from '../lib/mp'
import { rpc } from '../lib/api'
import { errText } from '../lib/errors'
import ChatBox from '../components/ChatBox'
import { Spinner } from '../components/Ui'
import Avatar from '../components/Avatar'
export default function Lobby() {
  const { id = '' } = useParams(); const { t } = useI18n(); const nav = useNavigate(); const { session } = useAuth(); const { cats, title } = useCategories()
  const [room, setRoom] = useState<RoomState | null>(null); const [err, setErr] = useState(''); const [busy, setBusy] = useState(false); const [note, setNote] = useState(''); const [fl, setFl] = useState<{ friend_id: string; username: string; status: string }[]>([])
  useEffect(() => { rpc<typeof fl>('list_friends').then(x => setFl(x.filter(f => f.status === 'accepted'))).catch(() => {}) }, [])
  const load = useCallback(() => roomGet(id).then(r => { setRoom(r); setErr('') }).catch(e => setErr(errText(e, t))), [id, t])
  useEffect(() => { load()
    // Realtime tells us when somebody joins/leaves/starts; the 3s refresh is the safety net if the socket drops.
    const ch = supabase.channel('room-' + id)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'room_players', filter: 'room_id=eq.' + id }, load)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'rooms', filter: 'id=eq.' + id }, load).subscribe()
    const h = setInterval(load, 3000)
    return () => { clearInterval(h); supabase.removeChannel(ch) } }, [id, load])
  useEffect(() => { if (room?.match_id && room.status !== 'lobby') nav('/match/' + room.match_id, { replace: true }) }, [room, nav])
  if (err && !room) return <div className="err">{err}<button className="btn sm" onClick={() => nav('/rooms')}>{t('rooms')}</button></div>
  if (!room) return <Spinner />
  const me = session?.user.id; const isHost = room.host === me; const link = location.origin + import.meta.env.BASE_URL + 'join/' + room.code
  const cat = cats?.find(c => c.code === room.category)
  const copy = async (s: string) => { try { await navigator.clipboard.writeText(s); setNote(t('copied')) } catch { setNote(s) } }
  const start = async () => { setBusy(true); setErr(''); try { await startMatch(id); await load() } catch (e) { setErr(errText(e, t)) } finally { setBusy(false) } }
  const leave = async () => { try { await leaveRoom(id) } catch { /* leaving anyway */ } nav('/rooms') }
  return (<section className="card"><h2>{room.name}</h2>
    <div className="codebox"><small>{t('roomCode')}</small><b dir="ltr">{room.code}</b></div>
    <div className="chips"><button className="chip" onClick={() => copy(room.code)}>📋 {t('copyCode')}</button><button className="chip" onClick={() => copy(link)}>🔗 {t('copyLink')}</button></div>
    {note && <small className="ok">{note}</small>}
    <small>{cat ? cat.icon + ' ' + title(cat) : room.category === 'custom' ? '📝' : room.category} · {t(('mode_' + room.mode) as 'mode_classic')} · {room.question_count} {t('question')}{room.rounds === 3 ? ' × 3 ' + t('roundWord') : ''} · {room.time_limit}{t('secs')}</small>
    {isHost && room.status === 'lobby' && fl.length > 0 && <div><small>{t('inviteFriend')}</small><div className="chips">{fl.filter(f => !room.players.some(p => p.id === f.friend_id)).map(f => <button key={f.friend_id} className="chip" onClick={async () => { try { await rpc('invite_friend', { p_room: id, p_friend: f.friend_id }); setNote(t('invited') + ': ' + f.username) } catch (e) { setErr(errText(e, t)) } }}>✉ {f.username}</button>)}</div></div>}
    {isHost && room.status === 'lobby' && room.mode !== 'survival' && <div><label className="chips"><button className={'chip' + (room.teams ? ' on' : '')} onClick={async () => { try { await setRoomTeams(id, !room.teams); await load() } catch (e) { setErr(errText(e, t)) } }}>👥 {t('teamsMode')}: {room.teams ? t('on') : t('off')}</button></label><small>{t('teamsHint')}</small></div>}
    <h3>{t('players')} ({room.players.length}/8)</h3>
    {room.teams && <div className="teams">{[1, 2].map(n => <div key={n} className={'team t' + n}><b>{t(('team' + n) as 'team1')}</b>
      <ul className="plist compact">{room.players.filter(p => p.team === n).map(p => <li key={p.id}><Avatar code={p.avatar} size={28} /><span>{p.username}{p.id === me ? ' ★' : ''}</span></li>)}</ul>
      {room.players.find(p => p.id === me)?.team !== n && <button className="btn sm" onClick={async () => { try { await setTeam(id, n); await load() } catch (e) { setErr(errText(e, t)) } }}>{t('joinTeam')}</button>}</div>)}</div>}
    {!room.teams && <ul className="plist">{room.players.map(p => <li key={p.id}><Avatar code={p.avatar} size={40} /><span>{p.username}{p.id === me ? ' (' + t('youLabel') + ')' : ''}</span><small>Lv {p.level}</small>{p.is_host && <b className="badge">{t('host')}</b>}</li>)}</ul>}
    {room.players.length >= 2 && <div><b>🎯 {t('predict')}</b><br /><small>{t('predictHint')}</small><div className="chips">{room.players.filter(p => p.id !== me).map(p => <button key={p.id} className={'chip' + (room.my_prediction === p.id ? ' on' : '')} onClick={async () => { try { await setPrediction(id, p.id); await load() } catch (e) { setErr(errText(e, t)) } }}>{p.username}</button>)}</div></div>}
    {err && <div className="err">{err}</div>}
    {isHost ? <button className="btn" disabled={busy || room.players.length < 2} onClick={start}>{room.players.length < 2 ? t('needTwo') : '▶ ' + t('start')}</button> : <p className="center">{t('waitHost')}</p>}
    <ChatBox roomId={id} />
    <button className="btn sm" onClick={leave}>{t('leaveRoom')}</button><Reminder /></section>)
}
