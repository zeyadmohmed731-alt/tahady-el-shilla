import { useEffect, useState } from 'react'
import ayat from '../lib/ayat.json'   // text fetched from api.alquran.cloud (quran-uthmani), see PHASE4.md
export default function Reminder() {
  const [i, setI] = useState(() => Math.floor(Math.random() * ayat.length))
  useEffect(() => { const h = setInterval(() => setI(n => (n + 1) % ayat.length), 20000); return () => clearInterval(h) }, [])
  const a = ayat[i]
  return (<div className="reminder"><div>اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ ﷺ</div>
    <div className="ayah">﴿ {a.text} ﴾<small> [{a.name}: {a.a}]</small></div></div>)
}
