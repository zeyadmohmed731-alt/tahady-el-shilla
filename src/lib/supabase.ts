import { createClient } from '@supabase/supabase-js'
declare global { interface Window { APP_CONFIG?: { SUPABASE_URL?: string; SUPABASE_ANON_KEY?: string } } }
const c = window.APP_CONFIG || {}
const url = (c.SUPABASE_URL || (import.meta.env.VITE_SUPABASE_URL as string | undefined) || '').trim()
const key = (c.SUPABASE_ANON_KEY || (import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined) || '').trim()
function isSecretKey(k: string) {   // refuse service_role / secret keys in the browser
  if (k.startsWith('sb_secret_')) return true
  try { return JSON.parse(atob(k.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).role === 'service_role' } catch { return false }
}
export const secretKey = isSecretKey(key)
export const configured = !secretKey && /^https:\/\/[^\s]+\.supabase\.co\/?$/.test(url) && key.length > 20 && !/PASTE_|YOUR-/i.test(url + key)
export const supabase = createClient(configured ? url : 'http://localhost', configured ? key : 'missing')
export type Profile = { id: string; username: string; avatar: string; xp: number; level: number; streak: number; is_admin?: boolean }
