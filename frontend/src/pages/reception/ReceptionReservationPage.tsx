// =============================================================================
// pages/reception/ReceptionReservationPage.tsx — resepsiyonun rezervasyon işlem sayfası
// -----------------------------------------------------------------------------
// NE YAPAR? GET /reservations/{id} ile ayrıntıyı çeker (personel olduğu için oda numarası da
// gelir) ve duruma göre işlem sunar:
//   CONFIRMED  : "Check-in yap" (usp_check_in) ve "Gelmedi" (usp_mark_no_show, gerekçeyle)
//   CHECKED_IN : konaklama paneli (StayPanel): hesap, ek hizmet, check-out
//   diğerleri  : yalnız bilgi
// Check-in'in ön koşullarını (ödenmiş olmak, giriş günü olmak, odanın hazır olması)
// prosedür denetler; uymuyorsa 400/409 mesajı olduğu gibi gösterilir. Ekran kuralı
// tekrar yazmaz, böylece iki yerde farklılaşma riski olmaz.
// YETKİ: Başka otelin rezervasyonu 404 (ReservationService.requireAccessible).
// BAĞLANTILAR: api/reception.ts, StayPanel, TodayPage/ReservationSearchPage bağlantıları.
// =============================================================================
import { useState } from 'react'
import { Link, useParams } from 'react-router'
import { ApiError } from '../../api/client'
import { formatDate, nightsBetween } from '../../api/format'
import { checkIn, fetchStayForReservation, markNoShow } from '../../api/reception'
import { fetchReservation } from '../../api/reservations'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { StatusBadge } from '../../components/StatusBadge'
import { StayPanel } from './StayPanel'

export function ReceptionReservationPage() {
  const { id } = useParams()
  const reservationId = Number(id)
  const validId = Number.isInteger(reservationId) && reservationId > 0

  // Rezervasyon + (konaklıyorsa) konaklama kaydı. Konaklama ayrı uçtan gelir çünkü hesap ve
  // check-out uç noktaları stayId ister.
  const { state, reload } = useApi(async (signal) => {
    if (!validId) return null
    const reservation = await fetchReservation(reservationId, signal)
    const stay = reservation.status === 'CHECKED_IN' ? await fetchStayForReservation(reservationId, signal) : null
    return { reservation, stay }
  }, [reservationId])

  const [busy, setBusy] = useState<'checkin' | 'noshow' | null>(null)
  const [error, setError] = useState<ApiError | null>(null)
  const [noShowReason, setNoShowReason] = useState('')
  const [message, setMessage] = useState<string | null>(null)

  if (!validId) return <EmptyState title="Geçersiz rezervasyon adresi" />
  if (state.status === 'loading') return <LoadingState label="Rezervasyon yükleniyor…" />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={state.error.status === 404 ? undefined : reload} />
  if (!state.data) return null
  const { reservation: r, stay } = state.data

  // Ortak işlem çalıştırıcı: düğmeyi kilitler, hatayı yakalar, başarıda sayfayı yeniler.
  async function run(kind: 'checkin' | 'noshow', action: () => Promise<unknown>, success: string) {
    setBusy(kind)
    setError(null)
    setMessage(null)
    try {
      await action()
      setMessage(success)
      reload()
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setBusy(null)
    }
  }

  return (
    <article className="stack">
      <nav aria-label="Sayfa yolu" className="breadcrumb"><Link to="/reception/reservations">Rezervasyonlar</Link> / {r.reservationCode}</nav>
      <header className="section-header">
        <div>
          <h2>{r.reservationCode}</h2>
          <p className="muted">{r.roomTypeName}{r.roomNumber ? ` · Oda ${r.roomNumber}` : ''}</p>
        </div>
        <StatusBadge status={r.status} />
      </header>

      {message && <p className="notice notice--info" role="status">{message}</p>}
      {error && <ErrorNotice error={error} />}

      <section className="card">
        <dl className="facts">
          <dt>Giriş</dt><dd>{formatDate(r.checkInDate, true)}</dd>
          <dt>Çıkış</dt><dd>{formatDate(r.checkOutDate, true)}</dd>
          <dt>Süre</dt><dd>{nightsBetween(r.checkInDate, r.checkOutDate)} gece · {r.partySize} kişi</dd>
          <dt>Oda bedeli</dt><dd><Money amount={r.roomAmount} /></dd>
        </dl>
        <h3>Konaklayacak kişiler</h3>
        {/* Kimlik bildirimi: personel tam belge numarasını görür (misafir ekranında maskeli). */}
        {(r.occupants ?? []).length === 0
          ? <p className="muted">Kişi bilgisi girilmemiş. Misafir kendi hesabından veya girişte eklenmeli.</p>
          : (
            <ol className="occupant-list">
              {(r.occupants ?? []).map((o) => (
                <li key={o.position}>{o.firstName} {o.lastName} — {o.documentType === 'PASSPORT' ? 'Pasaport' : 'Kimlik'} {o.documentCountry} {o.documentNumber} · {formatDate(o.birthDate)}</li>
              ))}
            </ol>
          )}
      </section>

      {r.status === 'CONFIRMED' && (
        <section className="card">
          <h3>Giriş işlemleri</h3>
          <div className="form-actions">
            <Button loading={busy === 'checkin'} disabled={busy !== null}
                    onClick={() => run('checkin', () => checkIn(r.id), 'Check-in yapıldı; oda dolu olarak işaretlendi.')}>
              Check-in yap
            </Button>
          </div>
          {/* Gelmedi: prosedür giriş gününün ertesi 14.00'ten önce izin vermez (51003). */}
          <div className="field" style={{ marginTop: 'var(--space-4)' }}>
            <label className="field__label" htmlFor="noshow-reason">Gelmedi gerekçesi</label>
            <input id="noshow-reason" className="field__input" maxLength={300} value={noShowReason}
                   onChange={(e) => setNoShowReason(e.target.value)} />
          </div>
          <div className="form-actions">
            <Button variant="danger" loading={busy === 'noshow'} disabled={busy !== null || !noShowReason.trim()}
                    onClick={() => run('noshow', () => markNoShow(r.id, noShowReason.trim()), 'Rezervasyon "gelmedi" olarak işaretlendi.')}>
              Gelmedi olarak işaretle
            </Button>
          </div>
        </section>
      )}

      {r.status === 'CHECKED_IN' && stay && <StayPanel stay={stay} hotelId={r.hotelId} onCheckedOut={reload} />}
    </article>
  )
}
