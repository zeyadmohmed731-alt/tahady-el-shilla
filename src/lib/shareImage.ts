export type ShareCard = { title: string; sub: string; big: string; bigLabel: string; rows: { name: string; value: string; me?: boolean }[]; footer: string; text: string }
const FONT = '"Segoe UI", Tahoma, Arial, sans-serif'
// Draws the result card on a canvas in the browser. Nothing is uploaded anywhere.
export function drawCard(c: ShareCard): HTMLCanvasElement {
  const W = 1080, rows = c.rows.slice(0, 8), H = 640 + rows.length * 96 + 140
  const cv = document.createElement('canvas'); cv.width = W; cv.height = H; const g = cv.getContext('2d')!
  const bg = g.createLinearGradient(0, 0, 0, H); bg.addColorStop(0, '#0a1a4a'); bg.addColorStop(1, '#030816'); g.fillStyle = bg; g.fillRect(0, 0, W, H)
  g.strokeStyle = '#1ab8ff'; g.lineWidth = 6; g.strokeRect(30, 30, W - 60, H - 60)
  g.textAlign = 'center'; g.direction = 'rtl'
  g.fillStyle = '#1ab8ff'; g.font = `bold 78px ${FONT}`; g.fillText('تحدي الشلة', W / 2, 140)
  g.fillStyle = '#ffffff'; g.font = `bold 56px ${FONT}`; g.fillText(c.title, W / 2, 250)
  g.fillStyle = '#9fb3d9'; g.font = `38px ${FONT}`; g.fillText(c.sub, W / 2, 320)
  g.fillStyle = '#ffd24a'; g.font = `bold 190px ${FONT}`; g.fillText(c.big, W / 2, 530)
  g.fillStyle = '#9fb3d9'; g.font = `40px ${FONT}`; g.fillText(c.bigLabel, W / 2, 600)
  rows.forEach((r, i) => { const y = 650 + i * 96
    g.fillStyle = r.me ? 'rgba(26,184,255,.28)' : 'rgba(255,255,255,.07)'; g.fillRect(80, y, W - 160, 80)
    g.fillStyle = '#fff'; g.font = `bold 40px ${FONT}`; g.textAlign = 'right'; g.fillText((i + 1) + '. ' + r.name.slice(0, 22), W - 110, y + 54)
    g.textAlign = 'left'; g.fillStyle = '#ffd24a'; g.fillText(r.value, 110, y + 54) })
  g.textAlign = 'center'; g.fillStyle = '#1ab8ff'; g.font = `34px ${FONT}`; g.fillText(c.footer, W / 2, H - 70)
  return cv
}
export async function shareCard(c: ShareCard): Promise<'shared' | 'downloaded'> {
  const blob: Blob = await new Promise((res, rej) => drawCard(c).toBlob(b => b ? res(b) : rej(new Error('IMAGE_FAILED')), 'image/png'))
  const file = new File([blob], 'tahady-result.png', { type: 'image/png' })
  const nav = navigator as Navigator & { canShare?: (d: ShareData) => boolean }
  if (nav.canShare && nav.canShare({ files: [file] })) { try { await nav.share({ files: [file], text: c.text }); return 'shared' } catch (e) { if ((e as Error).name === 'AbortError') return 'shared' } }
  const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'tahady-result.png'; document.body.appendChild(a); a.click(); a.remove()
  setTimeout(() => URL.revokeObjectURL(a.href), 10000); return 'downloaded'
}
