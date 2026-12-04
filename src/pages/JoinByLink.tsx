import { useEffect, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useI18n } from '../lib/i18n'
import { joinRoom } from '../lib/mp'
import { errText } from '../lib/errors'
import { Spinner } from '../components/Ui'
export default function JoinByLink() {
  const { code = '' } = useParams(); const nav = useNavigate(); const { t } = useI18n(); const [err, setErr] = useState('')
  useEffect(() => { joinRoom(code).then(id => nav('/room/' + id, { replace: true })).catch(e => setErr(errText(e, t))) }, [code])   // eslint-disable-line react-hooks/exhaustive-deps
  return err ? <div className="err">{err}<button className="btn sm" onClick={() => nav('/rooms')}>{t('rooms')}</button></div> : <Spinner />
}
