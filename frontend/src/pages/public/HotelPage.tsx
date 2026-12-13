// =============================================================================
// pages/public/HotelPage.tsx — otel ayrıntısı: bilgiler, olanaklar, oda tipleri
// -----------------------------------------------------------------------------
// NE YAPAR? Adresteki :id ile iki isteği AYNI ANDA atar (Promise.all):
//   GET /hotels/{id}            -> adres, telefon, giriş/çıkış saatleri, olanaklar
//   GET /hotels/{id}/room-types -> oda tipleri, kapasite ve taban fiyat
// Paralel çağrı, ikisini sırayla beklemekten hızlıdır. Biri başarısız olursa
// (ör. otel yok -> 404) tüm sayfa hata durumuna geçer.
// "Bu otelde müsaitlik ara" bağlantısı otel numarasını /search?hotelId=.. ile
// AvailabilityPage'e taşır; form o oteli seçili açılır.
// BAĞLANTILAR: api/hotels.ts, components/Money (taban fiyat), components/Rating.
// =============================================================================
import { Link, useParams } from 'react-router'
import { fetchHotel, fetchRoomTypes } from '../../api/hotels'
import { useApi } from '../../api/useApi'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { Rating } from '../../components/Rating'

export function HotelPage() {
  // useParams adresin değişken kısmını metin olarak verir ("/hotels/2" -> "2").
  const { id } = useParams()
  const hotelId = Number(id)
  // Number("abc") NaN'dır; geçersiz adreste backend'e boşuna istek atılmaz.
  const validId = Number.isInteger(hotelId) && hotelId > 0

  const { state, reload } = useApi(async (signal) => {
    if (!validId) return null
    const [hotel, roomTypes] = await Promise.all([fetchHotel(hotelId, signal), fetchRoomTypes(hotelId, signal)])
    return { hotel, roomTypes }
  }, [hotelId])

  if (!validId) return <EmptyState title="Geçersiz otel adresi" action={<Link to="/">Otellere dön</Link>} />
  if (state.status === 'loading') return <LoadingState label="Otel bilgileri yükleniyor…" />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={state.error.status === 404 ? undefined : reload} />
  if (!state.data) return null

  const { hotel, roomTypes } = state.data
  return (
    <article className="hotel-detail">
      {/* Geri dönüş bağlantısı: "breadcrumb" (sayfa yolu) */}
      <nav aria-label="Sayfa yolu" className="breadcrumb"><Link to="/">Oteller</Link> / {hotel.name}</nav>

      <header className="page-header">
        <h1>{hotel.name}</h1>
        <p>{hotel.city} · {hotel.address}</p>
        <Rating average={hotel.averageRating} count={hotel.reviewCount} />
      </header>

      {hotel.coverImageUrl && <img className="hotel-detail__image" src={hotel.coverImageUrl} alt={`${hotel.name} görünümü`} />}

      <div className="hotel-detail__grid">
        <section className="card">
          <h2>Otel hakkında</h2>
          {hotel.description && <p>{hotel.description}</p>}
          {/* <dl>: tanım listesi; etiket-değer çiftleri için anlamsal olarak doğru HTML öğesi. */}
          <dl className="facts">
            <dt>Giriş saati</dt><dd>{hotel.checkInTime}</dd>
            <dt>Çıkış saati</dt><dd>{hotel.checkOutTime}</dd>
            <dt>Telefon</dt><dd><a href={`tel:${hotel.phone}`}>{hotel.phone}</a></dd>
            <dt>E-posta</dt><dd><a href={`mailto:${hotel.contactEmail}`}>{hotel.contactEmail}</a></dd>
          </dl>
        </section>

        <section className="card">
          <h2>Olanaklar</h2>
          {/* hotel_amenities ara tablosu (çoka-çok ilişki): bir otelin birden çok olanağı olur. */}
          {hotel.amenities.length === 0
            ? <p className="muted">Bu otel için olanak bilgisi girilmemiş.</p>
            : <ul className="amenities">{hotel.amenities.map((a) => <li key={a.id}>{a.name}</li>)}</ul>}
        </section>
      </div>

      <section className="room-types">
        <div className="section-header">
          <h2>Oda tipleri</h2>
          <Link to={`/search?hotelId=${hotel.id}`} className="btn btn--primary">Bu otelde müsaitlik ara</Link>
        </div>
        {roomTypes.length === 0
          ? <EmptyState title="Satışta oda tipi yok" />
          : (
            <div className="card-grid">
              {roomTypes.map((rt) => (
                <div key={rt.id} className="card room-type">
                  <h3>{rt.name}</h3>
                  <p className="muted">En fazla {rt.capacity} kişi</p>
                  {rt.description && <p>{rt.description}</p>}
                  {/* Taban fiyat: sezon fiyatı tanımlı gecelerde gerçek fiyat farklıdır;
                      kesin tutar müsaitlik aramasında gece gece hesaplanır (fn_night_prices). */}
                  <p className="room-type__price">Gecelik başlangıç fiyatı: <Money amount={rt.basePrice} /></p>
                </div>
              ))}
            </div>
          )}
      </section>
    </article>
  )
}
