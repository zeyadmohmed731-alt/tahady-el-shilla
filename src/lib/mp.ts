import { rpc } from './api'
export type MpPlayer = { id: string; username: string; avatar: string; level: number; score: number; correct: number; answered: boolean; placement: number | null; xp: number; present: boolean; team?: number | null; alive?: boolean }
export type MpState = { id: string; room_id: string; status: 'playing' | 'finished'; phase: 'question' | 'reveal'; current_index: number; total: number; time_limit: number; mode: string; ranked: boolean; category: string
  phase_started_at: string; server_now: string; players: MpPlayer[]; question: { id: string; body: string; options: string[] } | null; my_choice: number | null
  reveal: { correct_index: number; explanation: string | null; answers: { player: string; chosen: number; is_correct: boolean; points: number }[] } | null; xp_total_awarded: number; rounds?: number; round_size?: number; round_pts?: Record<string, Record<string, number>> | null; my_prediction?: string | null; prediction_hit?: boolean | null; teams?: boolean; team_scores?: { '1': number; '2': number } }
export const createRoom = (a: { category: string; name: string; mode: string; count: number; difficulty: string; time: number; rounds?: number }) =>
  rpc<{ room_id: string; code: string }[]>('create_room_v2', { p_category: a.category, p_name: a.name || null, p_mode: a.mode, p_count: a.count, p_difficulty: a.difficulty, p_time: a.time, p_rounds: a.rounds ?? 1 }).then(r => r[0])
export const joinRoom = (code: string) => rpc<string>('join_room', { p_code: code })
export const leaveRoom = (room: string) => rpc<void>('leave_room', { p_room: room })
export const startMatch = (room: string) => rpc<string>('start_match', { p_room: room })
export const mpGet = (m: string) => rpc<MpState>('mp_get', { p_match: m })
export const mpTick = (m: string) => rpc<void>('mp_tick', { p_match: m })
export const mpAnswer = (m: string, i: number, c: number, w = 0) => rpc<{ accepted: boolean }>('mp_answer', { p_match: m, p_index: i, p_choice: c, p_wager: w })
export type RoomState = { id: string; code: string; name: string; host: string; status: string; category: string; mode: string; question_count: number; difficulty: string; time_limit: number; match_id: string | null
  rounds?: number; my_prediction?: string | null; teams?: boolean; players: { id: string; username: string; avatar: string; level: number; is_host: boolean; team?: number | null }[] }
export const roomGet = (r: string) => rpc<RoomState>('room_get', { p_room: r })
export const sendMessage = (room: string, body: string) => rpc<void>('send_room_message', { p_room: room, p_body: body })
export const mutePlayer = (room: string, p: string, mute: boolean) => rpc<void>('mute_player', { p_room: room, p_player: p, p_mute: mute })
export const kickPlayer = (room: string, p: string) => rpc<void>('kick_player', { p_room: room, p_player: p })
export const setRoomTeams = (room: string, on: boolean) => rpc<void>('set_room_teams', { p_room: room, p_on: on })
export const setTeam = (room: string, team: number) => rpc<void>('set_team', { p_room: room, p_team: team })
export const rematch = (m: string) => rpc<string>('rematch', { p_match: m })
export const setPrediction = (room: string, p: string) => rpc<void>('set_prediction', { p_room: room, p_predicted: p })
