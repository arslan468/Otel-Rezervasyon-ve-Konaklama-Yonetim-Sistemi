// =============================================================================
// pages/public/AvailabilityPage.tsx — müsaitlik arama (otel + tarih + kişi sayısı)
// -----------------------------------------------------------------------------
// NE YAPAR?
//   1) Form: otel, giriş tarihi, çıkış tarihi, kişi sayısı.
//   2) "Ara" denince değerler ADRES ÇUBUĞUNA yazılır (/search?hotelId=1&checkIn=...).
//      NEDEN? Sonuç sayfası paylaşılabilir/yenilenebilir olur ve tarayıcının geri düğmesi
//      önceki aramaya döner. Form adresteki değerlerden doldurulur.
//   3) Adreste geçerli bir arama varsa GET /availability çağrılır. Backend
//      usp_find_available_rooms prosedürünü çalıştırır: çakışan rezervasyonu olmayan,
//      bakımda olmayan ve kapasitesi yeten odaları oda tipine göre sayar; fiyatı
//      fn_night_prices ile gece gece hesaplar (sezon fiyatı yoksa taban fiyat).
// İSTEMCİ DOĞRULAMASI: Prosedürdeki kuralların aynısı (V005: çıkış > giriş, geçmiş tarih
// yok, en fazla 30 gece; kişi 1–10). Amaç kullanıcıya anında geri bildirim; asıl kontrol
// yine prosedürdedir (THROW 51010 -> 400 VALIDATION_ERROR -> ErrorNotice).
// BAĞLANTILAR: api/hotels.ts searchAvailability, HotelPage'deki "müsaitlik ara" bağlantısı.
// Modern arayüz (17 Ara): her seçenek kartında temsili oda fotoğrafı (SmartImage + media/images.ts).
// Hero'daki hızlı arama (HomePage QuickSearch) da bu sayfaya aynı adres parametreleriyle gelir.
// 14. gün: misafir girişliyse her sonuçta "Rezervasyon yap" düğmesi var: POST /reservations
// (usp_create_reservation_hold) odayı 30 dk ayırır, ardından ayrıntı/ödeme sayfasına gidilir.
// Aynı anda başka biri son odayı aldıysa prosedür 409 CONFLICT döner; mesaj kartta gösterilir.
// =============================================================================
import { useState, type FormEvent } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import { ApiError } from '../../api/client'
import { addDays, formatDate, nightsBetween, todayInIstanbul } from '../../api/format'
import { fetchHotels, searchAvailability, type AvailabilityQuery } from '../../api/hotels'
import type { AvailabilityOption, AvailabilityResponse } from '../../api/types'
import { useApi, type ApiState } from '../../api/useApi'
import { createReservation } from '../../api/reservations'
import { useAuth } from '../../auth/AuthContext'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { FormField } from '../../components/FormField'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { SmartImage } from '../../components/SmartImage'
import { roomImage } from '../../media/images'

// Prosedürle aynı sınırlar (V005 usp_find_available_rooms, backend @Min(1) @Max(10)).
const MAX_NIGHTS = 30
const MAX_PARTY = 10

// Form değerleri: input'lar metin tutar, sayıya gönderimde çevrilir.
interface SearchForm {
  hotelId: string
  checkIn: string
  checkOut: string
  partySize: string
}

// Formu doğrular; hata yoksa API sorgusunu, varsa Türkçe mesajı döner.
function validate(form: SearchForm): { query?: AvailabilityQuery; error?: string } {
  const hotelId = Number(form.hotelId)
  const partySize = Number(form.partySize)
  if (!Number.isInteger(hotelId) || hotelId <= 0) return { error: 'Lütfen bir otel seçin.' }
  if (!form.checkIn || !form.checkOut) return { error: 'Giriş ve çıkış tarihlerini seçin.' }
  // "YYYY-MM-DD" metinleri sözlük sırasıyla karşılaştırılabilir (aynı uzunluk, büyükten küçüğe hane).
  if (form.checkIn < todayInIstanbul()) return { error: 'Geçmiş bir tarih için arama yapılamaz.' }
  if (form.checkOut <= form.checkIn) return { error: 'Çıkış tarihi giriş tarihinden sonra olmalıdır.' }
  if (nightsBetween(form.checkIn, form.checkOut) > MAX_NIGHTS) return { error: `En fazla ${MAX_NIGHTS} gecelik arama yapılabilir.` }
  if (!Number.isInteger(partySize) || partySize < 1 || partySize > MAX_PARTY) return { error: `Kişi sayısı 1 ile ${MAX_PARTY} arasında olmalıdır.` }
  return { query: { hotelId, checkInDate: form.checkIn, checkOutDate: form.checkOut, partySize } }
}

export function AvailabilityPage() {
  const [params, setParams] = useSearchParams()
  const today = todayInIstanbul()

  // Adresteki değerler; yoksa makul varsayılanlar (yarın giriş, 2 gece, 2 kişi).
  const fromUrl: SearchForm = {
    hotelId: params.get('hotelId') ?? '',
    checkIn: params.get('checkIn') ?? addDays(today, 1),
    checkOut: params.get('checkOut') ?? addDays(today, 3),
    partySize: params.get('partySize') ?? '2',
  }
  const [form, setForm] = useState<SearchForm>(fromUrl)
  const [formError, setFormError] = useState<string | null>(null)

  // Otel listesi açılır menü için (aynı GET /hotels).
  const hotels = useApi((signal) => fetchHotels(signal), [])

  // Yalnız adreste tam arama varsa (Ara'ya basılmışsa) sorgu oluşur. "submitted=1" işareti,
  // HotelPage'den sadece hotelId ile gelindiğinde aramanın kendiliğinden başlamamasını sağlar.
  const submitted = params.get('submitted') === '1'
  const { query } = submitted ? validate(fromUrl) : {}
  // Bağımlılık olarak sorgunun metin hali: aynı arama tekrar istek üretmez.
  const queryKey = query ? JSON.stringify(query) : ''
  const results = useApi(async (signal) => (query ? searchAvailability(query, signal) : null), [queryKey])

  // Tek bir alanı güncelleyen yardımcı (her input için ayrı fonksiyon yazmamak için).
  function update<K extends keyof SearchForm>(key: K, value: SearchForm[K]) {
    setForm((prev) => ({ ...prev, [key]: value }))
  }

  function handleSubmit(event: FormEvent) {
    // Tarayıcının sayfayı yeniden yükleyen varsayılan form gönderimi engellenir.
    event.preventDefault()
    const { error } = validate(form)
    setFormError(error ?? null)
    if (error) return
    setParams({ ...form, submitted: '1' })
  }

  return (
    <section>
      <header className="page-header page-header--banner">
        <p className="eyebrow">Rezervasyon</p>
        <h1>Müsaitlik ara</h1>
        <p>Fiyatlar gece gece hesaplanır; sezon dönemlerinde gecelik fiyat değişebilir.</p>
      </header>

      <form className="card search-form" onSubmit={handleSubmit} noValidate>
        <div className="form-grid">
          <FormField
            label="Otel"
            render={(id, describedBy) => (
              <select id={id} className="field__input" aria-describedby={describedBy}
                      value={form.hotelId} onChange={(e) => update('hotelId', e.target.value)}>
                <option value="">Otel seçin</option>
                {hotels.state.status === 'success' && hotels.state.data.map((h) => (
                  <option key={h.id} value={String(h.id)}>{h.name} ({h.city})</option>
                ))}
              </select>
            )}
            hint={hotels.state.status === 'loading' ? 'Oteller yükleniyor…' : undefined}
            error={hotels.state.status === 'error' ? hotels.state.error.message : undefined}
          />
          {/* min: tarayıcının takviminde geçmiş günler seçilemez. */}
          <FormField label="Giriş tarihi" type="date" min={today} value={form.checkIn}
                     onChange={(e) => update('checkIn', e.target.value)} />
          <FormField label="Çıkış tarihi" type="date" min={form.checkIn ? addDays(form.checkIn, 1) : today}
                     value={form.checkOut} onChange={(e) => update('checkOut', e.target.value)} />
          <FormField label="Kişi sayısı" type="number" min={1} max={MAX_PARTY} value={form.partySize}
                     onChange={(e) => update('partySize', e.target.value)} />
        </div>
        {formError && <p className="field__error" role="alert">{formError}</p>}
        <div className="form-actions">
          <Button type="submit">Ara</Button>
        </div>
      </form>

      {query && <SearchResults query={query} state={results.state} onRetry={results.reload} />}
    </section>
  )
}

// Sonuç bölümü: yükleniyor / hata / boş / liste.
function SearchResults({ query, state, onRetry }: {
  query: AvailabilityQuery
  state: ApiState<AvailabilityResponse | null>
  onRetry: () => void
}) {
  const { user } = useAuth()
  const nights = nightsBetween(query.checkInDate, query.checkOutDate)

  if (state.status === 'loading') return <LoadingState label="Boş odalar aranıyor…" />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={onRetry} />
  if (!state.data) return null

  const options = state.data.options
  return (
    <section className="results" aria-live="polite">
      <h2>
        {formatDate(query.checkInDate)} – {formatDate(query.checkOutDate)} · {nights} gece · {query.partySize} kişi
      </h2>
      {options.length === 0
        ? <EmptyState title="Bu tarihlerde uygun oda yok"
                      message="Farklı tarih veya kişi sayısı deneyin; kapasitesi yetmeyen oda tipleri listelenmez." />
        : options.map((option) => (
            <OptionCard key={option.roomTypeId} option={option} query={query} canBook={user?.role === 'GUEST'} />
          ))}
      {/* Rezervasyon için misafir girişi gerekir (POST /reservations yalnız GUEST rolüne açık). */}
      {options.length > 0 && !user && (
        <p className="notice notice--info">
          Rezervasyon yapmak için <Link to="/login">giriş yapın</Link> veya <Link to="/register">kayıt olun</Link>.
        </p>
      )}
    </section>
  )
}

// Tek oda tipi sonucu: boş oda sayısı, toplam tutar, açılır gece gece fiyat dökümü ve
// (misafirse) rezervasyon düğmesi.
function OptionCard({ option, query, canBook }: { option: AvailabilityOption; query: AvailabilityQuery; canBook: boolean }) {
  const navigate = useNavigate()
  const [booking, setBooking] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)

  async function handleBook() {
    setBooking(true)
    setError(null)
    try {
      // bookerGuestId gönderilmez: backend misafiri token'dan bulur (başkası adına rezervasyon yapılamaz).
      const created = await createReservation({
        roomTypeId: option.roomTypeId, checkInDate: query.checkInDate,
        checkOutDate: query.checkOutDate, partySize: query.partySize,
      })
      navigate(`/me/reservations/${created.id}`)
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
      setBooking(false)
    }
  }

  return (
    <article className="card option">
      {/* Temsili oda fotoğrafı (modern arayüz, 17 Ara). Yanıtta oda tipi kodu olmadığı için
          ada göre eşlenir: "Suit" -> suit fotoğrafı (media/images.ts roomImage). */}
      <SmartImage photo={roomImage(option.roomTypeName)} className="option__media" sizes="(max-width: 700px) 100vw, 260px" />
      <div className="option__main">
        <div>
          <h3>{option.roomTypeName}</h3>
          <p className="muted">En fazla {option.capacity} kişi · {option.availableCount} oda boş</p>
        </div>
        <div className="option__price">
          <span className="muted">Toplam oda tutarı</span>
          {/* roomAmount: gecelik fiyatların toplamı, backend'de DECIMAL olarak toplanır. */}
          <Money amount={option.roomAmount} className="option__total" />
          {canBook && <Button loading={booking} onClick={handleBook}>Rezervasyon yap</Button>}
        </div>
      </div>
      {/* <details>: JavaScript gerektirmeyen yerleşik aç/kapa; döküm istenirse görünür. */}
      <details>
        <summary>Gece gece fiyat</summary>
        <table className="nights">
          <thead><tr><th scope="col">Gece</th><th scope="col">Fiyat</th></tr></thead>
          <tbody>
            {option.nights.map((n) => (
              <tr key={n.nightDate}><td>{formatDate(n.nightDate, true)}</td><td><Money amount={n.unitPrice} /></td></tr>
            ))}
          </tbody>
        </table>
      </details>
      {error && <ErrorNotice error={error} title={error.status === 409 ? 'Oda artık müsait değil' : undefined} />}
    </article>
  )
}
