// =============================================================================
// pages/public/HomePage.tsx — ana sayfa: zincirdeki otellerin listesi
// -----------------------------------------------------------------------------
// NE YAPAR? GET /api/v1/hotels ile aktif otelleri (hotels tablosu, is_active = 1) çeker ve
// kart olarak gösterir: kapak fotoğrafı, ad, şehir, ortalama puan ve yorum sayısı.
// Karta tıklayınca otel ayrıntısına (/hotels/:id) gidilir.
// DURUMLAR (sözleşme 11.5): yükleniyor -> LoadingState, hata -> ErrorNotice + Tekrar dene,
// boş liste -> EmptyState. Veri her zaman gerçek API'den gelir; sabit/sahte otel listesi yok.
// BAĞLANTILAR: api/hotels.ts fetchHotels, api/useApi.ts, router/AppRoutes.tsx ("/").
// =============================================================================
import { Link } from 'react-router'
import { fetchHotels } from '../../api/hotels'
import type { HotelSummary } from '../../api/types'
import { useApi } from '../../api/useApi'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Rating } from '../../components/Rating'

export function HomePage() {
  // Bağımlılık listesi boş: liste sayfa açılışında bir kez çekilir.
  const { state, reload } = useApi((signal) => fetchHotels(signal), [])

  return (
    <section>
      <header className="page-header hero">
        <h1>Anadolu'nun dört köşesinde konaklama</h1>
        <p>Otelinizi seçin, tarihlerinize göre boş odaları ve gece gece fiyatları görün.</p>
        <Link to="/search" className="btn btn--primary">Müsaitlik ara</Link>
      </header>

      {state.status === 'loading' && <LoadingState label="Oteller yükleniyor…" />}
      {state.status === 'error' && <ErrorNotice error={state.error} onRetry={reload} />}
      {state.status === 'success' && (
        state.data.length === 0
          ? <EmptyState title="Şu anda satışta otel yok" message="Lütfen daha sonra tekrar bakın." />
          : (
            <div className="card-grid">
              {state.data.map((hotel) => <HotelCard key={hotel.id} hotel={hotel} />)}
            </div>
          )
      )}
    </section>
  )
}

// Tek otel kartı. Ayrı bileşen: HomePage okunur kalsın, kart başka sayfada da kullanılabilsin.
function HotelCard({ hotel }: { hotel: HotelSummary }) {
  return (
    <article className="card hotel-card">
      {hotel.coverImageUrl
        // loading="lazy": görünür alana gelmeyen fotoğraf indirilmez (mobilde veri tasarrufu).
        ? <img className="hotel-card__image" src={hotel.coverImageUrl} alt={`${hotel.name} görünümü`} loading="lazy" />
        : <div className="hotel-card__image hotel-card__image--empty" aria-hidden="true" />}
      <h2 className="hotel-card__title">
        {/* Bağlantı başlıkta: ekran okuyucu kartı otel adıyla duyurur. */}
        <Link to={`/hotels/${hotel.id}`}>{hotel.name}</Link>
      </h2>
      <p className="hotel-card__city">{hotel.city}</p>
      <Rating average={hotel.averageRating} count={hotel.reviewCount} />
    </article>
  )
}
