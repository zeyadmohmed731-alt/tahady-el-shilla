import { useI18n } from '../lib/i18n'
export const Spinner = () => { const { t } = useI18n(); return <div className="center"><div className="spin" /><p>{t('loading')}</p></div> }
export const ErrorBox = ({ msg, retry }: { msg: string; retry?: () => void }) => {
  const { t } = useI18n()
  return <div className="err">{msg}{retry && <button className="btn sm" onClick={retry}>{t('retry')}</button>}</div>
}
