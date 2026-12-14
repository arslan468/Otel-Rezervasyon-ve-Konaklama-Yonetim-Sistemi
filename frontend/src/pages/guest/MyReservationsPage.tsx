// =============================================================================
// pages/guest/MyReservationsPage.tsx — "Rezervasyonlarım" (yalnız GUEST)
// -----------------------------------------------------------------------------
// NE YAPAR? GET /me/reservations?scope=ACTIVE|PAST|ALL&page=&size= ile giriş yapan misafirin
// rezervasyonlarını sayfalı listeler. Sekme ve sayfa numarası adres çubuğunda tutulur
// (?scope=PAST&page=1): yenilemede/geri düğmesinde aynı görünüme dönülür.
// Kapsamlar (ReservationQueryRepository.scopeFilter):
//   ACTIVE : PENDING, CONFIRMED, CHECKED_IN (yaklaşan / süren)
//   PAST   : COMPLETED, CANCELLED, EXPIRED, NO_SHOW
// Backend yalnız token'daki misafirin kayıtlarını döndürür (guestId JWT'den); başka
// misafirin rezervasyonu bu listeye hiçbir parametreyle giremez.
// BAĞLANTILAR: api/reservations.ts fetchMyReservations, ReservationDetailPage (/me/reservations/:id).
// =============================================================================
import { Link, useSearchParams } from 'react-router'
import { formatDate } from '../../api/format'
import { fetchMyReservations, type ReservationScope } from '../../api/reservations'
import { useApi } from '../../api/useApi'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { Pagination } from '../../components/Pagination'
import { StatusBadge } from '../../components/StatusBadge'

const PAGE_SIZE = 10
// Sekmeler: kod -> Türkçe etiket.
const SCOPES: { value: ReservationScope; label: string }[] = [
  { value: 'ACTIVE', label: 'Yaklaşan ve süren' },
  { value: 'PAST', label: 'Geçmiş' },
  { value: 'ALL', label: 'Tümü' },
]

export function MyReservationsPage() {
  const [params, setParams] = useSearchParams()
  // Adresteki değer geçersizse varsayılan ACTIVE (ör. elle ?scope=xyz yazılırsa).
  const scopeParam = params.get('scope')
  const scope: ReservationScope = SCOPES.some((s) => s.value === scopeParam) ? (scopeParam as ReservationScope) : 'ACTIVE'
  const page = Math.max(0, Number(params.get('page') ?? 0) || 0)

  const { state, reload } = useApi((signal) => fetchMyReservations(scope, page, PAGE_SIZE, signal), [scope, page])

  return (
    <section>
      <header className="page-header section-header">
        <h1>Rezervasyonlarım</h1>
        <Link to="/search" className="btn btn--primary">Yeni rezervasyon</Link>
      </header>

      {/* role="tablist": sekme grubu; aria-selected seçili sekmeyi ekran okuyucuya bildirir. */}
      <div className="tabs" role="tablist" aria-label="Rezervasyon kapsamı">
        {SCOPES.map((s) => (
          <button key={s.value} type="button" role="tab" aria-selected={s.value === scope}
                  className={`tabs__tab${s.value === scope ? ' tabs__tab--active' : ''}`}
                  onClick={() => setParams({ scope: s.value })}>
            {s.label}
          </button>
        ))}
      </div>

      {state.status === 'loading' && <LoadingState label="Rezervasyonlar yükleniyor…" />}
      {state.status === 'error' && <ErrorNotice error={state.error} onRetry={reload} />}
      {state.status === 'success' && (state.data.items.length === 0
        ? <EmptyState title="Bu sekmede rezervasyon yok"
                      action={<Link to="/search" className="btn btn--secondary">Müsaitlik ara</Link>} />
        : (
          <>
            <div className="table-wrap">
              <table className="data-table">
                <thead>
                  <tr>
                    <th scope="col">Kod</th><th scope="col">Otel / oda tipi</th><th scope="col">Tarihler</th>
                    <th scope="col">Kişi</th><th scope="col">Durum</th><th scope="col" className="num">Tutar</th>
                  </tr>
                </thead>
                <tbody>
                  {state.data.items.map((r) => (
                    <tr key={r.id}>
                      <td><Link to={`/me/reservations/${r.id}`}>{r.reservationCode}</Link></td>
                      <td>{r.hotelName}<br /><span className="muted">{r.roomTypeName}</span></td>
                      <td>{formatDate(r.checkInDate)} – {formatDate(r.checkOutDate)}</td>
                      <td>{r.partySize}</td>
                      <td><StatusBadge status={r.status} /></td>
                      <td className="num"><Money amount={r.roomAmount} /></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <Pagination page={page} size={PAGE_SIZE} total={state.data.totalElements}
                        onChange={(p) => setParams({ scope, page: String(p) })} />
          </>
        ))}
    </section>
  )
}
