// =============================================================================
// pages/reception/TodayPage.tsx — günün giriş ve çıkış listesi
// -----------------------------------------------------------------------------
// NE YAPAR? GET /reception/events ile vw_today_arrivals_departures view'ını (V009) okur:
//   ARRIVAL  : bugün girişi olan, henüz check-in yapılmamış CONFIRMED rezervasyonlar
//   DEPARTURE: bugün çıkışı olan, konaklaması açık CHECKED_IN rezervasyonlar
// "Bugün" otelin saat dilimine (Europe/Istanbul) göre hesaplanır. Satırdan rezervasyon
// işlem sayfasına (check-in / hesap / check-out) gidilir.
// İki ayrı tablo: resepsiyonist sabah önce gelecekleri, öğlen çıkacakları görür.
// =============================================================================
import { Link } from 'react-router'
import { formatDateTime } from '../../api/format'
import { fetchEvents, type ReceptionEvent } from '../../api/reception'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { StatusBadge } from '../../components/StatusBadge'
import { useReceptionHotel } from '../../layouts/ReceptionLayout'

export function TodayPage() {
  const { queryHotelId, hotelId } = useReceptionHotel()
  const { state, reload } = useApi((signal) => fetchEvents(queryHotelId, signal), [hotelId])

  if (state.status === 'loading') return <LoadingState label="Günün listesi yükleniyor…" />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={reload} />

  const arrivals = state.data.filter((e) => e.eventType === 'ARRIVAL')
  const departures = state.data.filter((e) => e.eventType === 'DEPARTURE')
  return (
    <div className="stack">
      <div className="form-actions"><Button variant="secondary" onClick={reload}>Yenile</Button></div>
      <EventTable title={`Bugün gelecekler (${arrivals.length})`} events={arrivals} empty="Bugün beklenen giriş yok." />
      <EventTable title={`Bugün çıkacaklar (${departures.length})`} events={departures} empty="Bugün beklenen çıkış yok." />
    </div>
  )
}

function EventTable({ title, events, empty }: { title: string; events: ReceptionEvent[]; empty: string }) {
  return (
    <section>
      <h2>{title}</h2>
      {events.length === 0 ? <EmptyState title={empty} /> : (
        <div className="table-wrap">
          <table className="data-table">
            <thead>
              <tr><th scope="col">Kod</th><th scope="col">Misafir</th><th scope="col">Oda</th>
                <th scope="col">Planlanan saat</th><th scope="col">Durum</th></tr>
            </thead>
            <tbody>
              {events.map((e) => (
                <tr key={`${e.eventType}-${e.reservationId}`}>
                  <td><Link to={`/reception/reservations/${e.reservationId}`}>{e.reservationCode}</Link></td>
                  <td>{e.bookerName}</td>
                  <td>{e.roomNumber}</td>
                  {/* plannedAt UTC'dir; İstanbul saatiyle gösterilir (giriş 14.00, çıkış 12.00). */}
                  <td>{formatDateTime(e.plannedAt)}</td>
                  <td><StatusBadge status={e.reservationStatus} /></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  )
}
