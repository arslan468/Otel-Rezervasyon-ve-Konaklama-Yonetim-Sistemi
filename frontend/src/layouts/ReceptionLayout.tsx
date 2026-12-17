// =============================================================================
// layouts/ReceptionLayout.tsx — resepsiyon ekranlarının ortak çerçevesi
// -----------------------------------------------------------------------------
// NE YAPAR?
//   1) Hangi otelde çalışıldığını belirler:
//        RECEPTION -> token'daki kendi oteli (user.hotelId), değiştirilemez;
//        ADMIN     -> otel seçme kutusu; seçim sessionStorage'da tutulur.
//      Backend de aynı kuralı uygular (ReceptionService.resolveHotel): resepsiyon başka otel
//      isterse 403, yönetici otel vermezse 400. Ekran yalnız doğru değeri gönderir.
//   2) Alt sekmeler: Bugün, Rezervasyonlar, Odalar, Temizlik.
//   3) Seçilen oteli alt sayfalara React Router "outlet context" ile verir; alt sayfalar
//      useReceptionHotel() ile okur. (Her sayfa ayrı ayrı otel bulmasın.)
// BAĞLANTILAR: router/AppRoutes.tsx (/reception/*), pages/reception/*.
// =============================================================================
import { useState } from 'react'
import { NavLink, Outlet, useOutletContext } from 'react-router'
import { fetchHotels } from '../api/hotels'
import { useApi } from '../api/useApi'
import { useAuth } from '../auth/AuthContext'
import { EmptyState } from '../components/EmptyState'

// Alt sayfalara verilen bağlam: API çağrısına eklenecek hotelId (resepsiyonda undefined:
// backend kendi otelini kullanır) ve ekranda gösterilecek otel numarası.
export interface ReceptionContext {
  queryHotelId: number | undefined
  hotelId: number
}

const ADMIN_HOTEL_KEY = 'anadolu-hotels.reception-hotel'

export function useReceptionHotel(): ReceptionContext {
  return useOutletContext<ReceptionContext>()
}

export function ReceptionLayout() {
  const { user } = useAuth()
  const isAdmin = user?.role === 'ADMIN'
  // Otel listesi: yönetici için seçim kutusu, resepsiyon için başlıkta otel adı (herkese açık uç).
  const hotels = useApi((signal) => fetchHotels(signal), [])
  const [adminHotel, setAdminHotel] = useState<number | null>(() => {
    const saved = Number(sessionStorage.getItem(ADMIN_HOTEL_KEY))
    return Number.isInteger(saved) && saved > 0 ? saved : null
  })

  function chooseHotel(value: string) {
    const id = Number(value)
    setAdminHotel(id > 0 ? id : null)
    if (id > 0) sessionStorage.setItem(ADMIN_HOTEL_KEY, String(id))
  }

  // RequireRole bu yerleşimi yalnız RECEPTION/ADMIN'e açar; user burada dolu.
  const hotelId = isAdmin ? adminHotel : user?.hotelId ?? null
  const hotelName = hotels.state.status === 'success'
    ? hotels.state.data.find((h) => h.id === hotelId)?.name : undefined

  return (
    <section>
      {/* panel-hero: koyu degrade panel başlığı (modern arayüz, styles/components.css). */}
      <header className="page-header section-header panel-hero">
        <div>
          <h1>Resepsiyon</h1>
          <p>{hotelName ?? (hotelId ? `Otel #${hotelId}` : 'Otel seçilmedi')}</p>
        </div>
        {isAdmin && (
          <label className="field">
            <span className="field__label">Otel</span>
            <select className="field__input" value={adminHotel ?? ''} onChange={(e) => chooseHotel(e.target.value)}>
              <option value="">Otel seçin</option>
              {hotels.state.status === 'success' && hotels.state.data.map((h) => (
                <option key={h.id} value={h.id}>{h.name}</option>
              ))}
            </select>
          </label>
        )}
      </header>

      <nav className="tabs" aria-label="Resepsiyon menüsü">
        {/* end: /reception yalnız tam eşleşmede aktif görünsün. */}
        <NavLink to="/reception" end>Bugün</NavLink>
        <NavLink to="/reception/reservations">Rezervasyonlar</NavLink>
        <NavLink to="/reception/rooms">Odalar</NavLink>
        <NavLink to="/reception/cleaning">Temizlik</NavLink>
      </nav>

      {hotelId === null
        ? <EmptyState title="Önce bir otel seçin" message="Yönetici olarak hangi otelin resepsiyon ekranına bakacağınızı seçin." />
        : <Outlet context={{ queryHotelId: isAdmin ? hotelId : undefined, hotelId } satisfies ReceptionContext} />}
    </section>
  )
}
