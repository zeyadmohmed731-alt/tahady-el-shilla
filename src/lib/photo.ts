import { supabase } from './supabase'
import { rpc } from './api'
// Resize to a 256x256 square (center crop) JPEG on the device, then upload to the user's own file (<uid>.jpg).
export async function squareJpeg(file: File): Promise<Blob> {
  if (!file.type.startsWith('image/') || file.size > 10 * 1024 * 1024) throw new Error('BAD_IMAGE')
  const bmp = await createImageBitmap(file).catch(() => { throw new Error('BAD_IMAGE') })
  const s = Math.min(bmp.width, bmp.height); const c = document.createElement('canvas'); c.width = c.height = 256
  c.getContext('2d')!.drawImage(bmp, (bmp.width - s) / 2, (bmp.height - s) / 2, s, s, 0, 0, 256, 256)
  for (const q of [0.85, 0.7, 0.55]) { const b: Blob | null = await new Promise(r => c.toBlob(r, 'image/jpeg', q)); if (b && b.size <= 100 * 1024) return b }
  throw new Error('BAD_IMAGE')
}
export async function uploadPhoto(uid: string, file: File) {
  const blob = await squareJpeg(file)
  const { error } = await supabase.storage.from('profile-photos').upload(uid + '.jpg', blob, { upsert: true, contentType: 'image/jpeg' })
  if (error) throw new Error(error.message)
  await rpc('set_photo')
}
export async function removePhoto(uid: string, target?: string) {
  await rpc('clear_photo', target ? { p_player: target } : {})   // authority is checked on the server first
  await supabase.storage.from('profile-photos').remove([(target || uid) + '.jpg'])
}
