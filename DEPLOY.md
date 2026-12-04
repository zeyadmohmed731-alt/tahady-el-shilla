# نشر TAHADY EL SHILLA على GitHub Pages

> الحالة: المصادقة والملف الشخصي فقط. اللعب الفردي والجماعي لم يُبنَ في الواجهة بعد (المراحل 3-4). النشر الحالي = نسخة Phase 2.

## 1) Supabase
1. أنشئ مشروعًا على supabase.com.
2. SQL Editor: شغّل `supabase/schema.sql` كاملًا (إن كنت طبّقت نسخة قديمة شغّل بالترتيب ما ينقصك: `patch_001_rls_recursion_fix.sql` ثم `patch_002_question_selection.sql`).
3. (مشروع تجريبي) شغّل `supabase/test_rls.sql` وتأكد أنه يطبع ALL RLS TESTS PASSED.
4. فعّل Realtime للجداول: `alter publication supabase_realtime add table room_players, matches, match_players;`
5. Authentication > Providers: Email مفعّل. للاختبار السريع عطّل "Confirm email".
6. Authentication > URL Configuration:
   - Site URL: `https://USERNAME.github.io/REPO/`
   - Redirect URLs: نفس الرابط + `http://localhost:5173/**`
7. Project Settings > API: انسخ Project URL و anon public key. لا تنسخ service_role.

## 2) ملف الإعدادات
افتح `public/config.js` وضع القيمتين:
```
SUPABASE_URL: 'https://xxxx.supabase.co'
SUPABASE_ANON_KEY: 'eyJ...'
```
التطبيق يرفض أي مفتاح service_role تلقائيًا.

## 3) GitHub
1. أنشئ مستودعًا وارفع المشروع (فرع `main`).
2. Settings > Pages > Source: **GitHub Actions**.
3. أي push على main يشغّل `.github/workflows/deploy.yml` ويبني وينشر. الرابط: `https://USERNAME.github.io/REPO/`
4. لتغيير الإعدادات لاحقًا: عدّل `public/config.js` ثم push.
(اقتراح: شغّل `npm install` مرة محليًا وارفع `package-lock.json`.)

## 4) قائمة تحقق بعد النشر
- فتح الرابط يعرض صفحة الدخول (وليس رسالة ضبط الإعدادات).
- إنشاء حساب، تسجيل دخول، ظهور Dashboard، تعديل الملف الشخصي وحفظه.
- تحديث الصفحة (F5) على /profile لا يعطي 404 نهائي.
- تثبيت PWA يعمل (يحتاج HTTPS، وGitHub Pages يوفره).
