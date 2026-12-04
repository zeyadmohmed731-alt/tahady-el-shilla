let ctx: AudioContext | null = null
export const soundOn = () => localStorage.getItem('sound') !== 'off'
export function beep(ok: boolean) {
  if (!soundOn()) return
  try { ctx = ctx || new AudioContext(); const o = ctx.createOscillator(), g = ctx.createGain(); o.connect(g); g.connect(ctx.destination)
    o.frequency.value = ok ? 880 : 220; g.gain.value = 0.08; o.start(); o.stop(ctx.currentTime + (ok ? 0.15 : 0.3)) } catch { /* audio unavailable */ }
}
