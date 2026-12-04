import { createContext, useContext, useEffect, useState, ReactNode } from 'react'
const D0 = {
  ar: { app: 'تحدي الشلة', tag: 'PLAY TOGETHER. WIN TOGETHER.', login: 'تسجيل الدخول', register: 'إنشاء حساب', logout: 'خروج',
    email: 'البريد الإلكتروني', password: 'كلمة المرور', username: 'اسم اللاعب', dashboard: 'الرئيسية', profile: 'الملف الشخصي',
    level: 'المستوى', xp: 'نقاط الخبرة', streak: 'أيام متتالية', save: 'حفظ', saved: 'تم الحفظ', avatar: 'الصورة الرمزية',
    loading: 'جارٍ التحميل...', retry: 'إعادة المحاولة', offline: 'لا يوجد اتصال بالإنترنت', welcome: 'أهلاً',
    confirm: 'تم إرسال رسالة تأكيد إلى بريدك. أكّد حسابك ثم سجّل الدخول.', taken: 'اسم اللاعب مستخدم، اختر اسمًا آخر',
    badName: 'اسم اللاعب من 3 إلى 20 حرفًا', badPass: 'كلمة المرور 6 أحرف على الأقل', noAcc: 'ليس لديك حساب؟', haveAcc: 'لديك حساب؟',
    noEnv: 'لم يتم ضبط SUPABASE_URL و SUPABASE_ANON_KEY. عدّل public/config.js.', err: 'حدث خطأ', secretKey: 'تم وضع مفتاح سري (service_role) في الإعدادات. احذفه فورًا واستخدم anon key فقط، وغيّر المفتاح من لوحة Supabase.', solo: 'العب لوحدك', play: 'العب', chooseCat: 'اختر التصنيف', chooseDiff: 'اختر الصعوبة', qCount: 'عدد الأسئلة', startGame: 'ابدأ اللعب',
    cat_football: 'كرة القدم', cat_general: 'ثقافة عامة', cat_funny: 'مضحك', cat_science: 'علوم', cat_history: 'تاريخ',
    diff_easy: 'سهل', diff_medium: 'متوسط', diff_hard: 'صعب', question: 'سؤال', of: 'من', secs: 'ث', score: 'النقاط', correctWord: 'إجابة صحيحة!', wrongWord: 'إجابة خاطئة',
    timeUp: 'انتهى الوقت!', theAnswer: 'الإجابة الصحيحة', results: 'النتيجة', correctCount: 'الصحيحة', wrongCount: 'الخاطئة', successRate: 'نسبة النجاح', timeTaken: 'الوقت المستغرق',
    xpGained: 'خبرة مكتسبة', playAgain: 'العب مرة أخرى', backDash: 'العودة للرئيسية', toNext: 'للمستوى التالي', perfect: 'نتيجة كاملة! 🔥', starting: 'جارٍ تجهيز اللعبة...',
    e_NO_QUESTIONS: 'لا توجد أسئلة في هذا التصنيف بعد', e_default: 'حدث خطأ، حاول مرة أخرى', e_NOT_IN_MATCH: 'هذه المباراة غير موجودة', e_MATCH_FINISHED: 'المباراة انتهت بالفعل',
    mixNote: 'لو أسئلة هذا المستوى قليلة، يكمّل اللعب من مستويات أخرى في نفس التصنيف.', leave: 'إنهاء' },
  en: { app: 'TAHADY EL SHILLA', tag: 'PLAY TOGETHER. WIN TOGETHER.', login: 'Log in', register: 'Sign up', logout: 'Log out',
    email: 'Email', password: 'Password', username: 'Player name', dashboard: 'Home', profile: 'Profile',
    level: 'Level', xp: 'XP', streak: 'Day streak', save: 'Save', saved: 'Saved', avatar: 'Avatar',
    loading: 'Loading...', retry: 'Retry', offline: 'You are offline', welcome: 'Welcome',
    confirm: 'A confirmation email was sent. Confirm your account, then log in.', taken: 'Player name already taken',
    badName: 'Player name must be 3-20 characters', badPass: 'Password must be at least 6 characters', noAcc: 'No account?', haveAcc: 'Have an account?',
    noEnv: 'SUPABASE_URL and SUPABASE_ANON_KEY are not set. Edit public/config.js.', err: 'Something went wrong', secretKey: 'A secret (service_role) key was found in the config. Remove it now, use the anon key only, and rotate the key in Supabase.', solo: 'Play solo', play: 'Play', chooseCat: 'Choose a category', chooseDiff: 'Choose difficulty', qCount: 'Number of questions', startGame: 'Start game',
    cat_football: 'Football', cat_general: 'General Knowledge', cat_funny: 'Funny', cat_science: 'Science', cat_history: 'History',
    diff_easy: 'Easy', diff_medium: 'Medium', diff_hard: 'Hard', question: 'Question', of: 'of', secs: 's', score: 'Score', correctWord: 'Correct!', wrongWord: 'Wrong answer',
    timeUp: "Time's up!", theAnswer: 'Correct answer', results: 'Results', correctCount: 'Correct', wrongCount: 'Wrong', successRate: 'Success rate', timeTaken: 'Time taken',
    xpGained: 'XP gained', playAgain: 'Play again', backDash: 'Back to dashboard', toNext: 'to next level', perfect: 'Perfect score! 🔥', starting: 'Setting up your game...',
    e_NO_QUESTIONS: 'No questions in this category yet', e_default: 'Something went wrong, try again', e_NOT_IN_MATCH: 'This match was not found', e_MATCH_FINISHED: 'This match is already finished',
    mixNote: 'If this level has few questions, the game fills in from other levels of the same category.', leave: 'Quit' }
}
import { N } from './i18n2'
const D = { ar: { ...D0.ar, ...N.ar }, en: { ...D0.en, ...N.en } }
type Lang = 'ar' | 'en'
const Ctx = createContext<{ lang: Lang; t: (k: keyof typeof D.ar) => string; toggle: () => void }>(null!)
export const useI18n = () => useContext(Ctx)
export function I18nProvider({ children }: { children: ReactNode }) {
  const [lang, setLang] = useState<Lang>((localStorage.getItem('lang') as Lang) || 'ar')
  useEffect(() => {
    document.documentElement.lang = lang; document.documentElement.dir = lang === 'ar' ? 'rtl' : 'ltr'
    localStorage.setItem('lang', lang)
  }, [lang])
  return <Ctx.Provider value={{ lang, t: k => D[lang][k], toggle: () => setLang(l => (l === 'ar' ? 'en' : 'ar')) }}>{children}</Ctx.Provider>
}
