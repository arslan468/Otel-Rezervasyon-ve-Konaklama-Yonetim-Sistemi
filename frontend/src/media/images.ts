// =============================================================================
// media/images.ts — sitede kullanılan fotoğrafların tek kataloğu
// -----------------------------------------------------------------------------
// NE YAPAR? Şehir (otel) ve oda tipi fotoğraflarının adreslerini, fotoğrafçısını ve kaynak
// sayfasını tek yerde tutar. Sayfalar fotoğraf adresi yazmaz; buradaki yardımcıları çağırır:
//   hotelImage(hotel)      -> otelin şehrine göre temsili şehir fotoğrafı (HomePage, HotelPage)
//   roomImage(codeOrName)  -> oda tipine göre temsili oda fotoğrafı (HotelPage, AvailabilityPage)
//   HERO_IMAGE / LOBBY_IMAGE / POOL_IMAGE -> ana sayfa ve giriş ekranı arka planları
//
// LİSANS: Tüm fotoğraflar Unsplash'tan, "Unsplash License" ile (https://unsplash.com/license):
// ticari kullanım dahil ücretsiz, izin istemeden kullanılabilir; atıf zorunlu değil ama
// nezaketen fotoğrafçı adı docs/gorsel-kaynaklari.md dosyasında ve sitenin alt bilgisinde
// ("Görseller: Unsplash") verilir. Yalnız ücretsiz (Unsplash+ olmayan) fotoğraflar seçildi.
//
// NEDEN CDN (images.unsplash.com) ve dosyayı repoya koymak değil?
//   1) Unsplash kendi API kurallarında fotoğrafların doğrudan kendi CDN'inden gösterilmesini
//      (hotlink) ister; CDN, ekran genişliğine göre boyutu (w=...) ve biçimi (auto=format ->
//      WebP/AVIF) anında üretir. Repoya megabaytlarca JPEG eklemek gerekmez.
//   2) Fotoğraf yüklenemezse (internet yok, CDN kapalı) SmartImage bileşeni marka renklerinde
//      bir degrade gösterir; sayfa bozulmaz (components/SmartImage.tsx).
//
// ÖNEMLİ: Fotoğraflar TEMSİLİDİR; gerçek otel binası değil, otelin bulunduğu şehirden bir
// manzara veya örnek bir otel odasıdır. Veritabanında (hotels tablosu) fotoğraf sütunu yoktur
// (docs/decisions.md: hotel_images bu sürümde yok); API'deki coverImageUrl doluysa o önceliklidir.
// =============================================================================

// Bir Unsplash fotoğrafının künyesi. id: CDN'deki dosya adı ("photo-..."),
// page: fotoğrafın Unsplash'taki sayfası, author: fotoğrafçının Unsplash kullanıcı adı.
export interface PhotoCredit {
  id: string
  page: string
  author: string
  // Ekran okuyucu için Türkçe açıklama (img alt). Fotoğrafta ne olduğunu söyler.
  alt: string
}

// CDN adresini üretir. w: istenen genişlik (piksel). auto=format: tarayıcı destekliyorsa
// WebP/AVIF gelir (daha küçük dosya); fit=crop + q=75: kırpılmış, iyi kalite/boyut dengesi.
export function photoUrl(photo: PhotoCredit, width = 1200): string {
  return `https://images.unsplash.com/${photo.id}?auto=format&fit=crop&w=${width}&q=75`
}

// srcSet: tarayıcı ekran genişliğine (ve retina yoğunluğuna) göre bu boyutlardan birini seçer;
// telefon 2400 piksellik fotoğrafı boşuna indirmez.
export function photoSrcSet(photo: PhotoCredit, widths: number[] = [480, 800, 1200, 1600]): string {
  return widths.map((w) => `${photoUrl(photo, w)} ${w}w`).join(', ')
}

// ---- Şehir fotoğrafları (dört otel: hotels.code = IST, ANK, SIV, CNK) ---------------
const CITY_PHOTOS = {
  IST: {
    id: 'photo-1623439844752-524658b16ce6',
    page: 'https://unsplash.com/photos/suleymaniye-mosque-skyline-in-istanbul-2uemAqyp9rk',
    author: 'ibuzn',
    alt: 'Süleymaniye Camii ve İstanbul siluetinin limandan görünümü',
  },
  ANK: {
    id: 'photo-1728113278031-30d24597673d',
    page: 'https://unsplash.com/photos/a-castle-with-a-flag-on-top-of-it-ozW-I1FsDxc',
    author: 'cengizozarpat',
    alt: 'Ankara Kalesi surları ve üzerinde dalgalanan Türk bayrağı',
  },
  SIV: {
    id: 'photo-1657089451005-fbb7a23f4954',
    page: 'https://unsplash.com/photos/a-large-brick-building-with-towers-xDu5SZt2M14',
    author: 'birleylii',
    alt: 'Sivas’ta minareli tarihi Selçuklu yapısı',
  },
  CNK: {
    id: 'photo-1794798505697-238502bf2926',
    page: 'https://unsplash.com/photos/arid-layered-hills-at-golden-hour-qmWlY90JkiM',
    author: 'ahmetyuksek',
    alt: 'Çankırı’nın katmanlı tepeleri ve kuru dere yatakları, gün batımı',
  },
} satisfies Record<string, PhotoCredit>

// Şehir adından koda eşleme: kod bilinmiyorsa (yeni otel eklendiyse) şehir adına bakılır.
// toLocaleLowerCase('tr'): "İstanbul" -> "istanbul" (Türkçe İ/ı kuralıyla doğru küçültme).
const CITY_BY_NAME: Record<string, keyof typeof CITY_PHOTOS> = {
  istanbul: 'IST', ankara: 'ANK', sivas: 'SIV', 'çankırı': 'CNK', cankiri: 'CNK',
}

// ---- Oda fotoğrafları (room_types.code = STANDARD, DELUXE, SUITE) -----------------------
const ROOM_PHOTOS = {
  STANDARD: {
    id: 'photo-1611892440504-42a792e24d32',
    page: 'https://unsplash.com/photos/hotel-bedroom-with-wooden-bed-T5pL6ciEn-I',
    author: 'visualsofdana',
    alt: 'Ahşap yataklı, sade ve aydınlık standart otel odası',
  },
  DELUXE: {
    id: 'photo-1618773928121-c32242e63f39',
    page: 'https://unsplash.com/photos/white-bed-linen-with-throw-pillows-Yrxr3bsPdS0',
    author: 'vojtechbruzek',
    alt: 'Geniş yataklı, yastıklarla süslü deluxe oda',
  },
  SUITE: {
    id: 'photo-1582719478250-c89cae4dc85b',
    page: 'https://unsplash.com/photos/white-bed-linen-with-brown-wooden-bed-frame-67-sOi7mVIk',
    author: 'akaunas',
    alt: 'Ahşap çerçeveli büyük yatağı olan suit oda',
  },
} satisfies Record<string, PhotoCredit>

// ---- Genel atmosfer fotoğrafları ---------------------------------------------------------
// Ana sayfa kahraman (hero) alanı: Boğaz'dan geçen vapur, Eminönü siluetiyle.
export const HERO_IMAGE: PhotoCredit = {
  id: 'photo-1589561454226-796a8aa89b05',
  page: 'https://unsplash.com/photos/ferry-crossing-bosphorus-in-istanbul-WA1u0scVLZU',
  author: 'yapici',
  alt: 'İstanbul Boğazı’nda vapur ve Eminönü siluet',
}

// Giriş/kayıt ekranı arka planı: modern otel lobisi.
export const LOBBY_IMAGE: PhotoCredit = {
  id: 'photo-1621293954908-907159247fc8',
  page: 'https://unsplash.com/photos/modern-hotel-lobby-with-designer-furniture-and-wood-walls-zSG-kd-L6vw',
  author: 'framesforyourheart',
  alt: 'Ahşap duvarlı, tasarım mobilyalı modern otel lobisi',
}

// Ana sayfadaki "deneyim" bölümü: havuz.
export const POOL_IMAGE: PhotoCredit = {
  id: 'photo-1551882547-ff40c63fe5fa',
  page: 'https://unsplash.com/photos/a-large-swimming-pool-surrounded-by-palm-trees-_pPHgeHz1uk',
  author: 'bugaiova_valeriya',
  alt: 'Palmiyelerle çevrili büyük otel havuzu',
}

// Otelin şehir fotoğrafını bulur. Önce otel kodu (IST...), sonra şehir adı denenir.
// Hiçbiri tutmazsa undefined döner; çağıran taraf degrade yer tutucu gösterir.
export function hotelImage(hotel: { code?: string; city?: string }): PhotoCredit | undefined {
  const byCode = hotel.code ? (CITY_PHOTOS as Record<string, PhotoCredit>)[hotel.code.toUpperCase()] : undefined
  if (byCode) return byCode
  const key = hotel.city ? CITY_BY_NAME[hotel.city.toLocaleLowerCase('tr')] : undefined
  return key ? CITY_PHOTOS[key] : undefined
}

// Oda tipinin fotoğrafını bulur. Kod (SUITE) veya ad ("Suit", "Deluxe Oda") kabul eder:
// müsaitlik yanıtında (AvailabilityOption) kod yok, yalnız ad var; bu yüzden ad da eşlenir.
export function roomImage(codeOrName: string): PhotoCredit {
  const text = codeOrName.toLocaleLowerCase('tr')
  if (text.includes('suit')) return ROOM_PHOTOS.SUITE
  if (text.includes('deluxe') || text.includes('delüks')) return ROOM_PHOTOS.DELUXE
  // Bilinmeyen yeni oda tipleri standart oda fotoğrafıyla gösterilir.
  return ROOM_PHOTOS.STANDARD
}

// Alt bilgi ve docs/gorsel-kaynaklari.md için tüm fotoğrafların listesi.
export const ALL_PHOTOS: PhotoCredit[] = [
  HERO_IMAGE, LOBBY_IMAGE, POOL_IMAGE,
  ...Object.values(CITY_PHOTOS), ...Object.values(ROOM_PHOTOS),
]
