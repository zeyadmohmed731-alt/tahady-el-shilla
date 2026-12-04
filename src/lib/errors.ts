import type { useI18n } from './i18n'
// Server functions raise short codes (NO_QUESTIONS, NOT_IN_MATCH, ...). Show a friendly text, never a raw stack.
export function errText(e: unknown, t: ReturnType<typeof useI18n>['t']): string {
  const m = e instanceof Error ? e.message : String(e)
  if (m === 'NO_QUESTIONS') return t('e_NO_QUESTIONS')
  if (m === 'NOT_IN_MATCH') return t('e_NOT_IN_MATCH')
  if (m === 'MATCH_FINISHED') return t('e_MATCH_FINISHED')
  const k = ('e_' + m) as Parameters<typeof t>[0]
  const x = t(k); if (x && x !== undefined) return x
  return t('e_default') + ' (' + m.slice(0, 80) + ')'
}
