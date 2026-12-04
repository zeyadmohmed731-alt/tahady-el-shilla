import { useEffect, useState } from 'react'
import { useI18n } from '../lib/i18n'
import { rpc } from '../lib/api'
import { supabase } from '../lib/supabase'
type Stats = { games: number; room_games: number; wins: number; win_rate: number; best_score: number; correct: number; achievements: string[] }
type Hist = { match_id: string; kind: string; category: string; score: number; correct: number; total: number; placement: number | null; players: number; xp: number; finished_at: string }
type Ach = { code: string; title_ar: string; title_en: string; icon: string; desc_ar: string; desc_en: string }
export default function StatsPanel() {
  const { t, lang } = useI18n(); const [s, setS] = useState<Stats | null>(null); const [h, setH] = useState<Hist[]>([]); const [ach, setAch] = useState<Ach[]>([]); const [err, setErr] = useState('')
  useEffect(() => {
    rpc<Stats>('my_stats').then(setS).catch(e => setErr(e.message))
    rpc<Hist[]>('my_history', { p_limit: 10 }).then(setH).catch(() => {})
    supabase.from('achievements').select('code,title_ar,title_en,icon,desc_ar,desc_en').then(({ data }) => setAch((data as Ach[]) || []))
  }, [])
  if (err) return <div className="err">{err}</div>
  if (!s) return null
  return (<section className="card" style={{ marginTop: 14 }}><h2>📊 {t('stats')}</h2>
    <div className="stats"><div><b>{s.games}</b>{t('gamesPlayed')}</div><div><b>{s.wins}</b>{t('winsWord')}</div><div><b>{s.win_rate}%</b>{t('winRate')}</div><div><b>{s.best_score}</b>{t('bestScore')}</div></div>
    <h3>🏆 {t('achievements')} ({s.achievements.length}/{ach.length})</h3>
    <div className="chips">{ach.map(a => { const got = s.achievements.includes(a.code); return <span key={a.code} className={'chip' + (got ? ' on' : '')} style={got ? undefined : { opacity: .45 }} title={lang === 'ar' ? a.desc_ar : a.desc_en}>{got ? a.icon : '🔒'} {lang === 'ar' ? a.title_ar : a.title_en}</span> })}</div>
    <h3>🕘 {t('history')}</h3>
    {h.length === 0 ? <p>{t('noHistory')}</p> : <ul className="plist compact">{h.map(x => <li key={x.match_id}><span>{t((x.kind + '_kind') as 'solo_kind')} · {x.category}</span><small>{x.correct}/{x.total}</small>{x.kind === 'room' && x.placement && <small>#{x.placement}/{x.players}</small>}<b>{x.score}</b></li>)}</ul>}
  </section>)
}
