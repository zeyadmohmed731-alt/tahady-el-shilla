import { useEffect, useState } from 'react'
import { supabase } from './supabase'
import { useI18n } from './i18n'
export type CategoryRow = { code: string; title_ar: string; title_en: string; icon: string }
export function useCategories() {
  const [cats, setCats] = useState<CategoryRow[] | null>(null); const [err, setErr] = useState('')
  useEffect(() => { supabase.from('categories').select('code,title_ar,title_en,icon').eq('active', true).order('sort')
    .then(({ data, error }) => error ? setErr(error.message) : setCats(data as CategoryRow[])) }, [])
  const { lang } = useI18n()
  const title = (c: CategoryRow) => (lang === 'ar' ? c.title_ar : c.title_en)
  return { cats, err, title }
}
