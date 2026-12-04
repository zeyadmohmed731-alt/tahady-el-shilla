import { useCallback, useEffect, useState } from 'react'
import { useAuth } from '../auth/AuthProvider'
import { rpc } from '../lib/api'
import { useCategories } from '../lib/cats'
// Admin screen: Arabic/English-neutral labels on purpose (admin only). Every action is a server function that checks is_admin.
type Q = { id: string; category: string; difficulty: string; body: string; options: string[]; correct_index: number; explanation: string | null; active: boolean; total: number }
type Rep = { id: string; question: string; body: string; options: string[]; correct_index: number; reason: string; created_at: string }
const blank = { id: null as string | null, category: 'general', difficulty: 'easy', body: '', options: ['', '', '', ''], correct: 0, explanation: '' }
export default function Admin() {
  const { profile } = useAuth(); const { cats } = useCategories()
  const [stats, setStats] = useState<Record<string, unknown> | null>(null); const [qs, setQs] = useState<Q[]>([]); const [search, setSearch] = useState(''); const [cat, setCat] = useState('')
  const [form, setForm] = useState(blank); const [msg, setMsg] = useState(''); const [reps, setReps] = useState<Rep[]>([]); const [json, setJson] = useState('')
  const say = (e: unknown) => setMsg(e instanceof Error ? e.message : String(e))
  const load = useCallback(() => {
    rpc<Record<string, unknown>>('admin_stats').then(setStats).catch(say)
    rpc<Q[]>('admin_list_questions', { p_search: search || null, p_category: cat || null, p_limit: 30, p_offset: 0 }).then(setQs).catch(say)
    rpc<Rep[]>('admin_reports').then(setReps).catch(say)
  }, [search, cat])
  useEffect(() => { if (profile?.is_admin) load() }, [profile, load])
  if (!profile?.is_admin) return <div className="err">Admins only</div>
  const save = async () => { try { await rpc('admin_upsert_question', { p_id: form.id, p_category: form.category, p_difficulty: form.difficulty, p_body: form.body, p_options: form.options, p_correct: form.correct, p_explanation: form.explanation || null, p_active: true }); setForm(blank); setMsg('Saved'); load() } catch (e) { say(e) } }
  const del = async (id: string) => { if (!confirm('Delete this question?')) return; try { await rpc('admin_delete_question', { p_id: id }); load() } catch (e) { say(e) } }
  const imp = async () => { try { const r = await rpc<unknown>('admin_import_questions', { p_items: JSON.parse(json) }); setMsg('Import: ' + JSON.stringify(r)); load() } catch (e) { say(e) } }
  const resolve = async (id: string, a: string) => { try { await rpc('admin_resolve_report', { p_id: id, p_action: a }); load() } catch (e) { say(e) } }
  return (<><section className="card"><h2>🛠 Admin</h2>
    {stats && <small>players {String(stats.players)} · finished matches {String(stats.matches)} · questions {String(stats.questions)} (active {String(stats.active_questions)}) · open reports {String(stats.open_reports)}</small>}
    {msg && <div className="ok">{msg}</div>}</section>
    <section className="card" style={{ marginTop: 14 }}><h3>{form.id ? 'Edit question' : 'Add question'}</h3>
      <select value={form.category} onChange={e => setForm({ ...form, category: e.target.value })}>{cats?.map(c => <option key={c.code} value={c.code}>{c.icon} {c.code}</option>)}</select>
      <select value={form.difficulty} onChange={e => setForm({ ...form, difficulty: e.target.value })}><option>easy</option><option>medium</option><option>hard</option></select>
      <input placeholder="Question" value={form.body} onChange={e => setForm({ ...form, body: e.target.value })} />
      {form.options.map((o, i) => <label key={i} className="chk"><input type="radio" style={{ width: 'auto' }} checked={form.correct === i} onChange={() => setForm({ ...form, correct: i })} /><input placeholder={'Option ' + 'ABCD'[i]} value={o} onChange={e => setForm({ ...form, options: form.options.map((x, j) => j === i ? e.target.value : x) })} /></label>)}
      <input placeholder="Explanation (optional)" value={form.explanation} onChange={e => setForm({ ...form, explanation: e.target.value })} />
      <button className="btn" onClick={save}>Save</button>{form.id && <button className="btn sm" onClick={() => setForm(blank)}>Cancel</button>}</section>
    <section className="card" style={{ marginTop: 14 }}><h3>Questions</h3>
      <input placeholder="Search" value={search} onChange={e => setSearch(e.target.value)} />
      <select value={cat} onChange={e => setCat(e.target.value)}><option value="">all</option>{cats?.map(c => <option key={c.code} value={c.code}>{c.code}</option>)}</select>
      <small>{qs[0]?.total ?? 0} found (showing 30)</small>
      <ul className="plist compact">{qs.map(q => <li key={q.id}><span>{q.body}</span><small>{q.category}/{q.difficulty}</small>
        <button className="btn sm" onClick={() => { setForm({ id: q.id, category: q.category, difficulty: q.difficulty, body: q.body, options: q.options, correct: q.correct_index, explanation: q.explanation || '' }); scrollTo(0, 0) }}>✎</button>
        <button className="btn sm" onClick={() => del(q.id)}>✕</button></li>)}</ul></section>
    <section className="card" style={{ marginTop: 14 }}><h3>Import JSON</h3><small>Array of {'{category, difficulty, body, options[4], correct_index, explanation}'}</small>
      <textarea rows={5} value={json} onChange={e => setJson(e.target.value)} style={{ width: '100%' }} /><button className="btn" onClick={imp} disabled={!json.trim()}>Import</button></section>
    <section className="card" style={{ marginTop: 14 }}><h3>Reports ({reps.length})</h3>
      {reps.length === 0 ? <small>No open reports</small> : <ul className="plist">{reps.map(r => <li key={r.id}><span>{r.body}<br /><small>{r.reason}</small></span>
        <button className="btn sm" onClick={() => resolve(r.id, 'dismissed')}>Dismiss</button><button className="btn sm" onClick={() => resolve(r.id, 'hidden')}>Hide</button></li>)}</ul>}</section></>)
}
