// =============================================================================
// components/ErrorNotice.tsx — hata kutusu (isteğe bağlı "Tekrar dene" düğmesiyle)
// -----------------------------------------------------------------------------
// NE YAPAR? Başarısız bir isteğin mesajını gösterir. ApiError verilirse durum koduna göre
// başlık seçer: 0 bağlantı yok, 403 yetki yok, 404 bulunamadı, 409 çakışma.
// role="alert": ekran okuyucu hatayı hemen okur.
// BAĞLANTI: useApi kancasının 'error' durumu, RequireRole'ün 403 ekranı.
// =============================================================================
import { ApiError } from '../api/client'
import { Button } from './Button'

interface ErrorNoticeProps {
  error?: ApiError
  title?: string
  message?: string
  onRetry?: () => void
}

// Durum koduna göre okunur başlık.
function titleFor(error: ApiError | undefined): string {
  if (!error) return 'Bir sorun oluştu'
  switch (error.status) {
    case 0: return 'Sunucuya bağlanılamadı'
    case 401: return 'Giriş yapmanız gerekiyor'
    case 403: return 'Bu işlem için yetkiniz yok'
    case 404: return 'Kayıt bulunamadı'
    case 409: return 'Çakışma oluştu'
    default: return 'Bir sorun oluştu'
  }
}

export function ErrorNotice({ error, title, message, onRetry }: ErrorNoticeProps) {
  return (
    <div className="notice notice--error" role="alert">
      <p className="notice__title">{title ?? titleFor(error)}</p>
      <p className="notice__text">{message ?? error?.message ?? 'Lütfen daha sonra tekrar deneyin.'}</p>
      {/* traceId: backend loglarında aynı isteği bulmak için (destek/hata ayıklama). */}
      {error?.traceId && <p className="notice__meta">İz kodu: {error.traceId}</p>}
      {onRetry && <Button variant="secondary" onClick={onRetry}>Tekrar dene</Button>}
    </div>
  )
}
