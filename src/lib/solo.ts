import { supabase } from './supabase'
export const DIFFS = ['easy', 'medium', 'hard'] as const
export const COUNTS = [5, 10, 15, 20] as const
export type Cat = string
export type Diff = (typeof DIFFS)[number]
export type SoloQuestion = { id: string; body: string; options: string[] }
export type SoloState = { id: string; status: 'playing' | 'finished'; category: Cat; difficulty: Diff; time_limit: number; current_index: number
  total: number; score: number; correct: number; questions: SoloQuestion[]; seconds_left: number }
export type SoloAnswer = { explanation?: string | null; is_correct: boolean; timed_out: boolean; points: number; correct_index: number; score: number; correct: number; finished: boolean }
export type SoloResult = { category: Cat; difficulty: Diff; score: number; correct: number; wrong: number; total: number; percent: number; seconds: number
  xp_awarded: number; xp_total: number; level: number; xp_in_level: number; xp_per_level: number }
// Every call goes through a server function; the browser never sees the answer key until after answering.
async function rpc<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args)
  if (error) throw new Error(error.message)
  return data as T
}
export const startSolo = (category: Cat, difficulty: Diff, count: number) => rpc<string>('start_solo', { p_category: category, p_difficulty: difficulty, p_count: count })
export const getSolo = (id: string) => rpc<SoloState>('solo_get', { p_match: id })
export const beginQuestion = (id: string, index: number) => rpc<number>('solo_begin', { p_match: id, p_index: index })
export const answerQuestion = (id: string, index: number, choice: number | null) => rpc<SoloAnswer>('solo_answer', { p_match: id, p_index: index, p_choice: choice })
export const getResult = (id: string) => rpc<SoloResult>('solo_result', { p_match: id })

export const startDaily = () => rpc<string>('start_daily', {})
export const reportQuestion = (q: string, reason: string) => rpc<void>('report_question', { p_question: q, p_reason: reason })
