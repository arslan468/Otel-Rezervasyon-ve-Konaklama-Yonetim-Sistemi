// =============================================================================
// pages/guest/PaymentPanel.tsx — PENDING rezervasyon için demo ödeme
// -----------------------------------------------------------------------------
// NE YAPAR? Ödeme yöntemlerini (GET /payment-methods) çeker, tutarı parçalara böldürür ve
// POST /reservations/{id}/demo-payment gönderir. Backend usp_pay_reservation'ı çağırır:
// tek transaction'da payment_operations + payments satırlarını yazar, rezervasyonu
// CONFIRMED yapar. Gerçek kart bilgisi ALINMAZ (demo; sözleşme: isDemo = true).
// İDEMPOTENCY: Aynı parçalarla tekrar denemede (ör. ağ koptu, yanıt gelmedi) AYNI anahtar
// gönderilir; ödeme zaten alındıysa backend ikinci kez tahsil etmez, ilk sonucu döner.
// Parçalar değişirse yeni anahtar üretilir (farklı istek, farklı anahtar).
// HATALAR: 409 süre doldu (51002 HOLD_EXPIRED) / durum uygun değil, 400 toplam eşit değil.
// BAĞLANTI: ReservationDetailPage, components/PaymentPartsEditor.
// =============================================================================
import { useRef, useState } from 'react'
import { ApiError } from '../../api/client'
import { newIdempotencyKey, toCents } from '../../api/format'
import { demoPayment, fetchPaymentMethods } from '../../api/reservations'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { isBalanced, normalizeParts, PaymentPartsEditor, type PaymentPartDraft } from '../../components/PaymentPartsEditor'

interface PaymentPanelProps {
  reservationId: number
  roomAmount: string
  onPaid: () => void
}

export function PaymentPanel({ reservationId, roomAmount, onPaid }: PaymentPanelProps) {
  const methods = useApi((signal) => fetchPaymentMethods(signal), [])
  const [parts, setParts] = useState<PaymentPartDraft[] | null>(null)
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)
  // Son gönderilen parçaların imzası ve anahtarı (yeniden denemede aynı anahtar için).
  const lastAttempt = useRef<{ signature: string; key: string } | null>(null)

  const totalCents = toCents(roomAmount) ?? 0

  if (methods.state.status === 'loading') return <LoadingState label="Ödeme yöntemleri yükleniyor…" />
  if (methods.state.status === 'error') return <ErrorNotice error={methods.state.error} onRetry={methods.reload} />
  const methodList = methods.state.data
  // İlk çizimde tek parça: ilk yöntem + tüm tutar.
  const currentParts = parts ?? [{ methodCode: methodList[0]?.code ?? '', amount: roomAmount }]

  async function handlePay() {
    const normalized = normalizeParts(currentParts)
    const signature = JSON.stringify(normalized)
    if (lastAttempt.current?.signature !== signature) {
      lastAttempt.current = { signature, key: newIdempotencyKey() }
    }
    setSubmitting(true)
    setError(null)
    try {
      await demoPayment(reservationId, lastAttempt.current.key, normalized)
      onPaid()
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <section className="card">
      <h2>Ödeme</h2>
      <p>Ödenecek oda bedeli: <Money amount={roomAmount} className="strong" /></p>
      <p className="muted">Bu bir demo ödemedir; kart bilgisi istenmez ve gerçek tahsilat yapılmaz.
        Tutarı en fazla 5 parçaya bölebilirsiniz.</p>
      <PaymentPartsEditor methods={methodList} totalCents={totalCents} parts={currentParts}
                          onChange={setParts} disabled={submitting} />
      {error && <ErrorNotice error={error} />}
      <div className="form-actions">
        <Button loading={submitting} disabled={!isBalanced(currentParts, totalCents)} onClick={handlePay}>
          Ödemeyi tamamla
        </Button>
      </div>
    </section>
  )
}
