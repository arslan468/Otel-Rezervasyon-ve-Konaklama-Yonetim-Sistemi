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
// MODERN ARAYÜZ (17 Ara): sayfa üstünde şehir fotoğraflı geniş başlık (hotel-hero),
// her oda tipinde temsili oda fotoğrafı (media/images.ts roomImage), kaydırınca beliren
// kartlar (Reveal). Veri ve istekler değişmedi; yalnız görünüm yenilendi.
// BAĞLANTILAR: api/hotels.ts, components/Money (taban fiyat), components/Rating,
// components/SmartImage + Reveal, stiller styles/pages.css "HotelPage" bölümü.
// =============================================================================
import { Link, useParams } from 'react-router'
import { fetchHotel, fetchRoomTypes } from '../../api/hotels'
import { useApi } from '../../api/useApi'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { Rating } from '../../components/Rating'
import { Reveal } from '../../components/Reveal'
import { SmartImage } from '../../components/SmartImage'
import { hotelImage, roomImage } from '../../media/images'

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
      {/* Şehir fotoğraflı geniş başlık: fotoğraf + koyu degrade + yazılar. */}
      <header className="hotel-hero full-bleed">
        <SmartImage photo={hotelImage(hotel)} src={hotel.coverImageUrl} className="hotel-hero__bg" eager
                    alt={`${hotel.city} şehrinden temsili görünüm`} />
        <div className="hotel-hero__shade" aria-hidden="true" />
        <div className="container hotel-hero__content">
          {/* Geri dönüş bağlantısı: "breadcrumb" (sayfa yolu) */}
          <nav aria-label="Sayfa yolu" className="breadcrumb breadcrumb--light"><Link to="/">Oteller</Link> / {hotel.name}</nav>
          <p className="eyebrow">{hotel.city}</p>
          <h1>{hotel.name}</h1>
          <p className="hotel-hero__address">{hotel.address}</p>
          <div className="hotel-hero__meta">
            <Rating average={hotel.averageRating} count={hotel.reviewCount} />
            <Link to={`/search?hotelId=${hotel.id}`} className="btn btn--primary">Müsaitlik ara</Link>
          </div>
        </div>
      </header>

      <div className="hotel-detail__grid">
        <Reveal as="section" className="card card--lift">
          <h2>Otel hakkında</h2>
          {hotel.description && <p>{hotel.description}</p>}
          {/* <dl>: tanım listesi; etiket-değer çiftleri için anlamsal olarak doğru HTML öğesi. */}
          <dl className="facts">
            <dt>Giriş saati</dt><dd>{hotel.checkInTime}</dd>
            <dt>Çıkış saati</dt><dd>{hotel.checkOutTime}</dd>
            <dt>Telefon</dt><dd><a href={`tel:${hotel.phone}`}>{hotel.phone}</a></dd>
            <dt>E-posta</dt><dd><a href={`mailto:${hotel.contactEmail}`}>{hotel.contactEmail}</a></dd>
          </dl>
        </Reveal>

        <Reveal as="section" className="card card--lift" delay={100}>
          <h2>Olanaklar</h2>
          {/* hotel_amenities ara tablosu (çoka-çok ilişki): bir otelin birden çok olanağı olur. */}
          {hotel.amenities.length === 0
            ? <p className="muted">Bu otel için olanak bilgisi girilmemiş.</p>
            : <ul className="amenities">{hotel.amenities.map((a) => <li key={a.id}>{a.name}</li>)}</ul>}
        </Reveal>
      </div>

      <section className="room-types">
        <div className="section-header">
          <div>
            <p className="eyebrow">Konaklama</p>
            <h2>Oda tipleri</h2>
          </div>
          <Link to={`/search?hotelId=${hotel.id}`} className="btn btn--secondary">Bu otelde müsaitlik ara</Link>
        </div>
        {roomTypes.length === 0
          ? <EmptyState title="Satışta oda tipi yok" />
          : (
            <div className="room-grid-cards">
              {roomTypes.map((rt, i) => (
                <Reveal key={rt.id} as="article" className="room-card" delay={i * 90}>
                  {/* Temsili oda fotoğrafı: oda tipi koduna göre (STANDARD/DELUXE/SUITE). */}
                  <div className="room-card__media">
                    <SmartImage photo={roomImage(rt.code || rt.name)} sizes="(max-width: 700px) 100vw, 33vw" />
                    <span className="room-card__capacity">{rt.capacity} kişi</span>
                  </div>
                  <div className="room-card__body">
                    <h3>{rt.name}</h3>
                    {rt.description && <p className="muted">{rt.description}</p>}
                    {/* Taban fiyat: sezon fiyatı tanımlı gecelerde gerçek fiyat farklıdır;
                        kesin tutar müsaitlik aramasında gece gece hesaplanır (fn_night_prices). */}
                    <p className="room-card__price"><span>Gecelik</span> <Money amount={rt.basePrice} /> <span>’den başlayan</span></p>
                    <Link to={`/search?hotelId=${hotel.id}`} className="btn btn--primary btn--block">Tarih seç</Link>
                  </div>
                </Reveal>
              ))}
            </div>
          )}
      </section>
    </article>
  )
}
