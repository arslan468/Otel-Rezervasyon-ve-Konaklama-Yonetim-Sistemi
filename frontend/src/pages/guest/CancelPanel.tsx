// =============================================================================
// pages/guest/CancelPanel.tsx — rezervasyon iptali (PENDING veya CONFIRMED)
// -----------------------------------------------------------------------------
// NE YAPAR? Gerekçe alır, kullanıcıdan ikinci kez onay ister ve
// POST /reservations/{id}/cancel gönderir. Backend usp_cancel_reservation'ı çağırır (V006).
// İADE KURALI (prosedürde, burada yalnız bilgi olarak yazılır):
//   - PENDING (ödenmemiş): iade yok, sadece oda serbest kalır.
//   - CONFIRMED: giriş günü 14.00'ten (İstanbul) en az 24 saat önce iptal -> ödenenin %50'si
//     iade; daha geç iptal -> iade yok. İade, ödeme parçalarına orantılı dağıtılır.
// Prosedür gece kilitlerini (reservation_nights) siler; oda aynı tarihlerde tekrar satılır.
// İki kez gönderim: aynı idempotency anahtarı -> ikinci iptal/iade oluşmaz.
// BAĞLANTI: ReservationDetailPage; api/reservations.ts cancelReservation.
// =============================================================================
import { useRef, useState } from 'react'
import { ApiError } from '../../api/client'
import { newIdempotencyKey } from '../../api/format'
import { cancelReservation, type CancellationResult } from '../../api/reservations'
import type { ReservationStatus } from '../../api/types'
import { Button } from '../../components/Button'
import { ErrorNotice } from '../../components/ErrorNotice'
import { Money } from '../../components/Money'

interface CancelPanelProps {
  reservationId: number
  status: ReservationStatus
  onCancelled: (result: CancellationResult) => void
}

export function CancelPanel({ reservationId, status, onCancelled }: CancelPanelProps) {
  const [open, setOpen] = useState(false)
  const [reason, setReason] = useState('')
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)
  // Panel açık kaldığı sürece aynı anahtar: "İptal et"e iki kez basılsa da tek iptal.
  const key = useRef(newIdempotencyKey())

  async function handleCancel() {
    setSubmitting(true)
    setError(null)
    try {
      onCancelled(await cancelReservation(reservationId, key.current, reason.trim()))
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setSubmitting(false)
    }
  }

  if (!open) {
    return (
      <div className="form-actions">
        <Button variant="secondary" onClick={() => setOpen(true)}>Rezervasyonu iptal et</Button>
      </div>
    )
  }

  return (
    <section className="card card--danger">
      <h2>İptal</h2>
      <p>
        {status === 'PENDING'
          ? 'Ödeme yapılmadığı için iade söz konusu değildir; oda serbest bırakılır.'
          : 'Giriş günü saat 14.00\'ten en az 24 saat önce iptal ederseniz ödediğiniz tutarın %50\'si iade edilir. Daha geç iptalde iade yapılmaz.'}
      </p>
      <div className="field">
        <label className="field__label" htmlFor="cancel-reason">İptal gerekçesi</label>
        {/* maxLength 300: backend @Size(max = 300) ile aynı. */}
        <textarea id="cancel-reason" className="field__input field__textarea" maxLength={300} value={reason}
                  onChange={(e) => setReason(e.target.value)} />
      </div>
      {error && <ErrorNotice error={error} />}
      <div className="form-actions">
        <Button variant="danger" loading={submitting} disabled={!reason.trim()} onClick={handleCancel}>
          İptali onayla
        </Button>
        <Button variant="ghost" disabled={submitting} onClick={() => setOpen(false)}>Vazgeç</Button>
      </div>
    </section>
  )
}

// İptal sonrası bilgi satırı: iade tutarı (0 ise "iade yok").
export function CancellationNotice({ result }: { result: CancellationResult }) {
  return (
    <p className="notice notice--info" role="status">
      Rezervasyon iptal edildi.{' '}
      {result.refundAmount === '0.00' || result.refundAmount === '0'
        ? 'İade yapılmadı.'
        : <>İade tutarı: <Money amount={result.refundAmount} /> (demo).</>}
    </p>
  )
}
