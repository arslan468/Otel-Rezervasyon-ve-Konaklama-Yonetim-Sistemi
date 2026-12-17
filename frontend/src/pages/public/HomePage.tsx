// =============================================================================
// pages/public/HomePage.tsx — ana sayfa: kahraman alanı, hızlı arama, oteller, özellikler
// -----------------------------------------------------------------------------
// NE YAPAR? GET /api/v1/hotels ile aktif otelleri (hotels tablosu, is_active = 1) çeker ve:
//   1) Hero: tam genişlik İstanbul fotoğrafı (yavaşça yakınlaşan "Ken Burns" animasyonu),
//      başlık ve HIZLI ARAMA kutusu (otel + tarihler + kişi). "Oda ara" düğmesi kullanıcıyı
//      /search?hotelId=..&checkIn=..&checkOut=..&partySize=..&submitted=1 adresine götürür;
//      AvailabilityPage bu parametreleri okuyup aramayı hemen başlatır (aynı URL sözleşmesi).
//   2) Rakamlar şeridi: otel/şehir sayısı API'den gelen listeden HESAPLANIR (sabit değil).
//   3) Otel kartları: şehir fotoğrafı (media/images.ts), şehir rozeti, puan; kaydırınca
//      sırayla beliren (Reveal) kartlar.
//   4) "Neden Anadolu Hotels": sistemin GERÇEK özellikleri (30 dk rezervasyon tutma, gece gece
//      fiyat, bölünmüş demo ödeme, online iptal). Uydurma yorum/puan yok.
// DURUMLAR (sözleşme 11.5): yükleniyor -> LoadingState, hata -> ErrorNotice + Tekrar dene,
// boş liste -> EmptyState. Otel listesi her zaman gerçek API'den gelir.
// BAĞLANTILAR: api/hotels.ts fetchHotels, api/useApi.ts, components/SmartImage + Reveal,
// router/AppRoutes.tsx ("/"), stiller styles/pages.css "HomePage" bölümü.
// =============================================================================
import { useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router'
import { addDays, todayInIstanbul } from '../../api/format'
import { fetchHotels } from '../../api/hotels'
import type { HotelSummary } from '../../api/types'
import { useApi } from '../../api/useApi'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { Rating } from '../../components/Rating'
import { Reveal } from '../../components/Reveal'
import { SmartImage } from '../../components/SmartImage'
import { HERO_IMAGE, POOL_IMAGE, hotelImage } from '../../media/images'

export function HomePage() {
  // Bağımlılık listesi boş: liste sayfa açılışında bir kez çekilir.
  const { state, reload } = useApi((signal) => fetchHotels(signal), [])
  const hotels = state.status === 'success' ? state.data : []
  // Şehir sayısı: aynı şehirde iki otel olursa bir kez sayılsın diye Set kullanılır.
  const cityCount = new Set(hotels.map((h) => h.city)).size

  return (
    <>
      {/* ---------------- 1) Hero ---------------- */}
      <section className="hero full-bleed" aria-labelledby="hero-title">
        <SmartImage photo={HERO_IMAGE} className="hero__bg" eager />
        {/* Fotoğraf üzerindeki koyu degrade: beyaz yazının her fotoğrafta okunması için. */}
        <div className="hero__shade" aria-hidden="true" />
        <div className="container hero__content">
          <p className="eyebrow hero__eyebrow">Anadolu Hotels · Online rezervasyon</p>
          <h1 id="hero-title" className="hero__title">
            Anadolu’nun dört köşesinde <span className="text-gradient">unutulmaz konaklama</span>
          </h1>
          <p className="hero__lead">
            İstanbul’dan Sivas’a, şehrin kalbinde konforlu odalar. Tarihlerinizi seçin, boş odaları ve
            gece gece fiyatları anında görün.
          </p>
          <QuickSearch hotels={hotels} />
        </div>
      </section>

      {/* ---------------- 2) Rakamlar ---------------- */}
      {hotels.length > 0 && (
        <Reveal className="stats-strip">
          <div><strong>{hotels.length}</strong><span>otel</span></div>
          <div><strong>{cityCount}</strong><span>şehir</span></div>
          <div><strong>30 dk</strong><span>ödeme için oda ayrılır</span></div>
          <div><strong>7/24</strong><span>online rezervasyon</span></div>
        </Reveal>
      )}

      {/* ---------------- 3) Oteller ---------------- */}
      <section className="section" aria-labelledby="hotels-title">
        <Reveal className="section-heading">
          <p className="eyebrow">Otellerimiz</p>
          <h2 id="hotels-title">Şehrinizi seçin, gerisini bize bırakın</h2>
          <p className="muted">Her otelimizde Standart, Deluxe ve Suit oda seçenekleri.</p>
        </Reveal>

        {state.status === 'loading' && <SkeletonGrid count={4} />}
        {state.status === 'error' && <ErrorNotice error={state.error} onRetry={reload} />}
        {state.status === 'success' && (
          state.data.length === 0
            ? <EmptyState title="Şu anda satışta otel yok" message="Lütfen daha sonra tekrar bakın." />
            : (
              <div className="hotel-grid">
                {/* delay: kartlar 90 ms arayla sırayla belirir. */}
                {state.data.map((hotel, i) => (
                  <Reveal key={hotel.id} delay={i * 90}><HotelCard hotel={hotel} /></Reveal>
                ))}
              </div>
            )
        )}
      </section>

      {/* ---------------- 4) Neden biz ---------------- */}
      <section className="section feature-split" aria-labelledby="why-title">
        <Reveal className="feature-split__media">
          <SmartImage photo={POOL_IMAGE} className="feature-split__img" sizes="(max-width: 900px) 100vw, 50vw" />
          <div className="floating-badge">
            <strong>Anında onay</strong>
            <span>Ödeme tamamlanınca rezervasyon kesinleşir</span>
          </div>
        </Reveal>
        <Reveal className="feature-split__text" delay={120}>
          <p className="eyebrow">Neden Anadolu Hotels?</p>
          <h2 id="why-title">Rezervasyon, olması gerektiği kadar kolay</h2>
          {/* Her madde sistemde gerçekten olan bir işleve karşılık gelir (yorumda kaynağı). */}
          <ul className="feature-list">
            {/* usp_create_reservation_hold: PENDING kayıt 30 dk tutulur (V005). */}
            <li><span className="feature-list__icon" aria-hidden="true">⏱</span>
              <div><strong>30 dakika oda güvencesi</strong><p>Seçtiğiniz oda ödeme süresince başkasına verilmez.</p></div></li>
            {/* fn_night_prices: sezon fiyatı her gece ayrı hesaplanır (V005). */}
            <li><span className="feature-list__icon" aria-hidden="true">₺</span>
              <div><strong>Şeffaf, gece gece fiyat</strong><p>Sezon fiyatları her gece için ayrı gösterilir; sürpriz yok.</p></div></li>
            {/* PaymentPartsEditor + usp_pay_reservation: tutar birden çok yönteme bölünebilir (V006). */}
            <li><span className="feature-list__icon" aria-hidden="true">⇄</span>
              <div><strong>Bölünebilir ödeme</strong><p>Tutarı birden fazla ödeme yöntemine paylaştırın.</p></div></li>
            {/* usp_cancel_reservation: misafir kendi rezervasyonunu iptal edebilir (V006). */}
            <li><span className="feature-list__icon" aria-hidden="true">✓</span>
              <div><strong>Online iptal</strong><p>Rezervasyonlarım ekranından tek tıkla iptal.</p></div></li>
          </ul>
          <Link to="/search" className="btn btn--primary btn--lg">Hemen oda ara</Link>
        </Reveal>
      </section>
    </>
  )
}

// ---- Hızlı arama kutusu (hero içinde) ----------------------------------------------------
// AvailabilityPage ile aynı adres parametrelerini üretir; doğrulamanın asıl yeri orasıdır.
// Burada yalnız kullanıcıyı yanlış yönlendirmeyecek kadar kontrol var (otel seçili mi,
// çıkış girişten sonra mı). Otel seçilmediyse arama sayfası formu boş açılır.
function QuickSearch({ hotels }: { hotels: HotelSummary[] }) {
  const navigate = useNavigate()
  const today = todayInIstanbul()
  const [hotelId, setHotelId] = useState('')
  const [checkIn, setCheckIn] = useState(addDays(today, 1))
  const [checkOut, setCheckOut] = useState(addDays(today, 3))
  const [partySize, setPartySize] = useState('2')

  function handleSubmit(event: FormEvent) {
    event.preventDefault()
    // Çıkış tarihi girişten önceyse bir gece sonrasına çekilir (yaygın kullanıcı hatası).
    const safeCheckOut = checkOut > checkIn ? checkOut : addDays(checkIn, 1)
    const params = new URLSearchParams({ checkIn, checkOut: safeCheckOut, partySize })
    if (hotelId) {
      params.set('hotelId', hotelId)
      params.set('submitted', '1') // AvailabilityPage aramayı kendiliğinden başlatsın
    }
    navigate(`/search?${params.toString()}`)
  }

  return (
    <form className="quick-search" onSubmit={handleSubmit} aria-label="Hızlı oda arama">
      <label className="quick-search__field">
        <span>Otel</span>
        <select value={hotelId} onChange={(e) => setHotelId(e.target.value)}>
          <option value="">Tüm oteller</option>
          {hotels.map((h) => <option key={h.id} value={String(h.id)}>{h.city} · {h.name}</option>)}
        </select>
      </label>
      <label className="quick-search__field">
        <span>Giriş</span>
        <input type="date" min={today} value={checkIn} onChange={(e) => setCheckIn(e.target.value)} />
      </label>
      <label className="quick-search__field">
        <span>Çıkış</span>
        <input type="date" min={addDays(checkIn || today, 1)} value={checkOut} onChange={(e) => setCheckOut(e.target.value)} />
      </label>
      <label className="quick-search__field quick-search__field--small">
        <span>Kişi</span>
        <input type="number" min={1} max={10} value={partySize} onChange={(e) => setPartySize(e.target.value)} />
      </label>
      <button type="submit" className="btn btn--primary btn--lg quick-search__submit">Oda ara</button>
    </form>
  )
}

// ---- Otel kartı --------------------------------------------------------------------------
// Ayrı bileşen: HomePage okunur kalsın. Kartın tamamı tıklanabilir (başlıktaki bağlantının
// ::after'ı kartı kaplar, CSS). Fotoğraf üzerine gelince yavaşça büyür.
function HotelCard({ hotel }: { hotel: HotelSummary }) {
  return (
    <article className="hotel-card">
      <div className="hotel-card__media">
        <SmartImage photo={hotelImage(hotel)} src={hotel.coverImageUrl} alt={`${hotel.city} şehrinden temsili görünüm`}
                    sizes="(max-width: 640px) 100vw, (max-width: 1100px) 50vw, 25vw" />
        <span className="hotel-card__city">{hotel.city}</span>
      </div>
      <div className="hotel-card__body">
        <h3 className="hotel-card__title">
          {/* Bağlantı başlıkta: ekran okuyucu kartı otel adıyla duyurur. */}
          <Link to={`/hotels/${hotel.id}`}>{hotel.name}</Link>
        </h3>
        <Rating average={hotel.averageRating} count={hotel.reviewCount} />
        <span className="hotel-card__cta" aria-hidden="true">Oteli keşfet <span className="arrow">→</span></span>
      </div>
    </article>
  )
}

// ---- İskelet kartlar ---------------------------------------------------------------------
// Yüklenirken kartların yerinde parlayan gri kutular: sayfa "zıplamaz", kullanıcı neyin
// geleceğini görür. role="status": ekran okuyucuya yükleme bilgisi verilir.
export function SkeletonGrid({ count }: { count: number }) {
  return (
    <div className="hotel-grid" role="status" aria-label="Oteller yükleniyor">
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className="skeleton-card">
          <div className="skeleton skeleton--media" />
          <div className="skeleton skeleton--line" />
          <div className="skeleton skeleton--line skeleton--short" />
        </div>
      ))}
    </div>
  )
}
