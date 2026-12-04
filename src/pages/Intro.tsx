import { useI18n } from '../lib/i18n'
export default function Intro({ done }: { done: () => void }) {
  const { t, toggle, lang } = useI18n()
  return (<main className="auth"><button className="btn sm lang" onClick={toggle}>{lang === 'ar' ? 'EN' : 'عربي'}</button>
    <section className="card center" style={{ position: 'relative', overflow: 'hidden', backgroundImage: `linear-gradient(rgba(8,10,20,.72), rgba(8,10,20,.82)), url(${import.meta.env.BASE_URL}creator.jpg)`, backgroundSize: 'cover', backgroundPosition: 'center top', color: '#fff' }}><h1 className="glow">{t('introTitle')}</h1>
      <p>{t('intro1')}</p><p>{t('intro2')}</p><p>{t('intro3')}</p><p><b>{t('intro4')}</b><br /><span dir="ltr">+201557349913</span></p>
      <a className="btn" href="https://wa.me/201557349913" target="_blank" rel="noopener noreferrer">💬 {t('contactMe')}</a>
      <button className="btn" onClick={done}>{t('introStart')}</button></section></main>)
}
