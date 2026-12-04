import { createContext, useContext, useEffect, useState, ReactNode } from 'react'
import type { Session } from '@supabase/supabase-js'
import { supabase, Profile } from '../lib/supabase'
type A = { session: Session | null; loading: boolean; profile: Profile | null; error: string; reload: () => void; setProfile: (p: Profile) => void }
const Ctx = createContext<A>(null!)
export const useAuth = () => useContext(Ctx)
export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null)
  const [loading, setLoading] = useState(true)
  const [profile, setProfile] = useState<Profile | null>(null)
  const [error, setError] = useState('')
  const [tick, setTick] = useState(0)
  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => { setSession(data.session); setLoading(false) })
      .catch(e => { setError(e.message); setLoading(false) })
    const { data } = supabase.auth.onAuthStateChange((_e, s) => setSession(s))
    return () => data.subscription.unsubscribe()
  }, [])
  useEffect(() => {
    if (!session) { setProfile(null); return }
    setError('')
    supabase.from('profiles').select('id,username,avatar,xp,level,streak,is_admin').eq('id', session.user.id).single()
      .then(({ data, error }) => { if (error) setError(error.message); else setProfile(data as Profile) })
  }, [session, tick])
  return <Ctx.Provider value={{ session, loading, profile, error, reload: () => setTick(n => n + 1), setProfile }}>{children}</Ctx.Provider>
}
