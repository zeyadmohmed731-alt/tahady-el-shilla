import { useState } from 'react'
import { supabase } from '../lib/supabase'
const BASE = import.meta.env.BASE_URL
export default function Avatar({ code, size = 48 }: { code: string; size?: number }) {
  const [bad, setBad] = useState(false)
  if (code.startsWith('ph:') && !bad) {   // uploaded photo: 'ph:<user id>.jpg?v=<version>'
    const [path, v] = code.slice(3).split('?v=')
    return <img className="av" src={supabase.storage.from('profile-photos').getPublicUrl(path).data.publicUrl + '?v=' + (v || '1')} width={size} height={size} alt="" onError={() => setBad(true)} />
  }
  if (/^av\d\d$/.test(code)) return <img className="av" src={`${BASE}avatars/${code}.svg`} width={size} height={size} alt="" />
  const emoji = code.startsWith('ph:') ? '🎮' : code
  return <span className="av emoji" style={{ width: size, height: size, fontSize: size * 0.6 }}>{emoji}</span>   // legacy emoji avatars
}
