import { useEffect, useState } from 'react'
import { useAuth } from '../auth/AuthProvider'
import { useI18n } from '../lib/i18n'
import { rpc } from '../lib/api'
import { errText } from '../lib/errors'
import { Spinner } from '../components/Ui'
import Avatar from '../components/Avatar'
type Row = { rank: number; player_id: string; username: string; avatar: string; level: number; value: number }
export default function Leaderboard() {
  const { t } = useI18n(); const { session } = useAuth()
  const [metric, setMetric] = useState('xp'); const [period, setPeriod] = useState('week'); const [fr, setFr] = useState(false)
  const [rows, setRows] = useState<Row[] | null>(null); const [err, setErr] = useState('')
  useEffect(() => { setRows(null); setErr('')
    rpc<Row[]>('leaderboard', { p_metric: metric, p_period: period, p_friends: fr, p_limit: 50 }).then(setRows).catch(e => setErr(errText(e, t))) }, [metric, period, fr, t])
  const Chips = ({ items, v, set }: { items: [string, string][]; v: string; set: (x: string) => void }) => <div className="chips">{items.map(([k, l]) => <button key={k} className={'chip' + (k === v ? ' on' : '')} onClick={() => set(k)}>{l}</button>)}</div>
  return (<section className="card"><h2>🏅 {t('leaderboard')}</h2>
    <Chips v={metric} set={setMetric} items={[['xp', t('lb_xp')], ['wins', t('lb_wins')]]} />
    <Chips v={period} set={setPeriod} items={[['week', t('lb_week')], ['month', t('lb_month')], ['all', t('lb_all')]]} />
    <label className="chk"><input type="checkbox" checked={fr} onChange={e => setFr(e.target.checked)} style={{ width: 'auto' }} /> {t('lb_friends')}</label>
    {err && <div className="err">{err}</div>}
    {!rows && !err ? <Spinner /> : rows && (rows.length === 0 ? <p className="center">{t('lb_empty')}</p> :
      <ul className="plist">{rows.map(r => <li key={r.player_id} style={r.player_id === session?.user.id ? { outline: '2px solid var(--neon)' } : undefined}>
        <b>{r.rank <= 3 ? ['🥇', '🥈', '🥉'][r.rank - 1] : r.rank}</b><Avatar code={r.avatar} size={36} /><span>{r.username}</span><small>Lv {r.level}</small><b>{r.value}</b></li>)}</ul>)}
  </section>)
}
