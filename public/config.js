// ===== إعدادات Supabase — عدّل القيمتين فقط =====
// Supabase Dashboard > Project Settings > API
// SUPABASE_URL      : Project URL  (مثال: https://abcdxyz.supabase.co)
// SUPABASE_ANON_KEY : anon public key  (أو publishable key)
// تحذير: لا تضع هنا مفتاح service_role أبدًا. التطبيق يرفضه تلقائيًا.
// مفتاح anon مصمم ليكون علنيًا؛ الحماية الفعلية من سياسات RLS في قاعدة البيانات.
window.APP_CONFIG = {
  SUPABASE_URL: 'PASTE_YOUR_PROJECT_URL_HERE',
  SUPABASE_ANON_KEY: 'PASTE_YOUR_ANON_PUBLIC_KEY_HERE'
}
