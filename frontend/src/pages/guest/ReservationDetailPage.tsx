// =============================================================================
// pages/guest/ReservationDetailPage.tsx — tek rezervasyonun ayrıntısı (misafir)
// -----------------------------------------------------------------------------
// NE YAPAR? GET /reservations/{id} ile ayrıntıyı çeker ve duruma göre panelleri açar:
//   PENDING   : 30 dk geri sayım + ödeme paneli + iptal + kişi listesi
//   CONFIRMED : kişi listesi + iptal (iade kuralı açıklamasıyla)
//   CHECKED_IN: kişi listesi (düzenlenebilir), ödeme/iptal yok
//   diğerleri : yalnız bilgi (salt okunur)
// Hangi işlemin hangi durumda yapılabileceğinin ASIL kuralı veritabanındadır
// (usp_pay_reservation yalnız PENDING, usp_cancel_reservation yalnız PENDING/CONFIRMED);
// ekran sadece anlamsız düğmeleri göstermez.
// YETKİ: Başkasının rezervasyon numarası yazılırsa backend 404 döner (varlığı bile
// söylenmez; ReservationService.requireAccessible). Ekran "bulunamadı" gösterir.
// BAĞLANTILAR: PaymentPanel, CancelPanel, OccupantsPanel, components/Countdown.
// =============================================================================
import { useState } from 'react'
import { Link, useParams } from 'react-router'
import { formatDate, formatDateTime, nightsBetween } from '../../api/format'
import { fetchReservation, type CancellationResult } from '../../api/reservations'
import { useApi } from '../../api/useApi'
import { Countdown } from '../../components/Countdown'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { StatusBadge } from '../../components/StatusBadge'
import { CancelPanel, CancellationNotice } from './CancelPanel'
import { OccupantsPanel } from './OccupantsPanel'
import { PaymentPanel } from './PaymentPanel'

export function ReservationDetailPage() {
  const { id } = useParams()
  const reservationId = Number(id)
  const validId = Number.isInteger(reservationId) && reservationId > 0
  const { state, reload } = useApi(async (signal) => (validId ? fetchReservation(reservationId, signal) : null), [reservationId])
  // İptal sonucu (iade tutarı) yeniden yüklemeden sonra da gösterilsin diye ayrı tutulur.
  const [cancellation, setCancellation] = useState<CancellationResult | null>(null)
  const [paid, setPaid] = useState(false)

  if (!validId) return <EmptyState title="Geçersiz rezervasyon adresi" />
  if (state.status === 'loading') return <LoadingState label="Rezervasyon yükleniyor…" />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={state.error.status === 404 ? undefined : reload} />
  const r = state.data
  if (!r) return null

  const nights = nightsBetween(r.checkInDate, r.checkOutDate)
  const canCancel = r.status === 'PENDING' || r.status === 'CONFIRMED'
  const canEditOccupants = r.status === 'PENDING' || r.status === 'CONFIRMED' || r.status === 'CHECKED_IN'

  return (
    <article className="stack">
      <nav aria-label="Sayfa yolu" className="breadcrumb"><Link to="/me/reservations">Rezervasyonlarım</Link> / {r.reservationCode}</nav>

      <header className="page-header section-header">
        <div>
          <h1>Rezervasyon {r.reservationCode}</h1>
          <p>{r.hotelName} · {r.roomTypeName}</p>
        </div>
        <StatusBadge status={r.status} />
      </header>

      {paid && r.status === 'CONFIRMED' && <p className="notice notice--info" role="status">Ödemeniz alındı, rezervasyonunuz onaylandı.</p>}
      {cancellation && <CancellationNotice result={cancellation} />}

      {/* Ödeme süresi: yalnız PENDING'de. Süre bitince sayfa yeniden yüklenir; job
          rezervasyonu EXPIRED yapmışsa yeni durum görünür. */}
      {r.status === 'PENDING' && r.holdExpiresAt && r.serverTime && (
        <p className="notice notice--warning">
          Oda sizin için ayrıldı. Ödeme için kalan süre: <Countdown expiresAt={r.holdExpiresAt} serverTime={r.serverTime} onExpire={reload} />
        </p>
      )}

      <section className="card">
        <dl className="facts">
          <dt>Giriş</dt><dd>{formatDate(r.checkInDate, true)}</dd>
          <dt>Çıkış</dt><dd>{formatDate(r.checkOutDate, true)}</dd>
          <dt>Süre</dt><dd>{nights} gece · {r.partySize} kişi</dd>
          <dt>Oda bedeli</dt><dd><Money amount={r.roomAmount} /></dd>
          {r.confirmedAt && (<><dt>Onay zamanı</dt><dd>{formatDateTime(r.confirmedAt)}</dd></>)}
        </dl>
        {/* Gece gece fiyat: rezervasyon anında reservation_nights'a kopyalanan (snapshot) fiyatlar;
            sonradan sezon fiyatı değişse de bu tutarlar değişmez. */}
        {r.nights && r.nights.length > 0 && (
          <details>
            <summary>Gece gece fiyat</summary>
            <table className="nights">
              <tbody>
                {r.nights.map((n) => <tr key={n.nightDate}><td>{formatDate(n.nightDate, true)}</td><td><Money amount={n.unitPrice} /></td></tr>)}
              </tbody>
            </table>
          </details>
        )}
      </section>

      {r.status === 'PENDING' && (
        <PaymentPanel reservationId={r.id} roomAmount={r.roomAmount} onPaid={() => { setPaid(true); reload() }} />
      )}

      <OccupantsPanel
        // key: rezervasyon yeniden yüklenince form kayıtlı listeyle sıfırlansın.
        key={r.version ?? r.status}
        reservationId={r.id} partySize={r.partySize} occupants={r.occupants ?? []}
        editable={canEditOccupants} onSaved={reload}
      />

      {canCancel && (
        <CancelPanel reservationId={r.id} status={r.status}
                     onCancelled={(result) => { setCancellation(result); reload() }} />
      )}
    </article>
  )
}
