// =============================================================================
// api/types.ts — backend JSON yanıtlarının TypeScript karşılıkları
// -----------------------------------------------------------------------------
// NE YAPAR? Spring Boot'taki DTO record'larının (backend/.../dto/*.java) birebir tip
// tanımlarını tutar. Bir alan adı backend'de değişip burada değişmezse, onu kullanan
// her ekran DERLEME hatası verir; hata tarayıcıda değil CI'da yakalanır.
// KURALLAR (proje sözleşmesi 11.5):
//   - Para alanları (roomAmount, unitPrice, basePrice...) STRING'dir. Backend DECIMAL(12,2)
//     değeri "1250.00" gibi metin olarak gönderir; JavaScript number'ı 0.1+0.2 hatası
//     yapacağı için para asla number'a çevrilip hesaplanmaz, yalnızca gösterilir (Money bileşeni).
//   - Tarihler: LocalDate -> "2026-12-20" (string), Instant -> "2026-12-13T08:20:14Z" (UTC string).
//   - Enum'lar string birleşimi (union) olarak yazılır; erasableSyntaxOnly ayarı TS enum'unu yasaklar.
// =============================================================================

// ---- Ortak ------------------------------------------------------------------

// common/DomainEnums.Role. GUEST: misafir, RECEPTION: resepsiyon personeli, ADMIN: müdür.
export type Role = 'GUEST' | 'RECEPTION' | 'ADMIN'

// common/DomainEnums.DocumentType: kayıt formundaki kimlik türü seçimi.
export type DocumentType = 'NATIONAL_ID' | 'PASSPORT'

// common/DomainEnums.ReservationStatus: reservations.status CHECK kısıtının (V002) değerleri.
export type ReservationStatus =
  | 'PENDING' | 'CONFIRMED' | 'CHECKED_IN' | 'COMPLETED' | 'CANCELLED' | 'EXPIRED' | 'NO_SHOW'

// common/ApiError: her hata yanıtının gövdesi (GlobalExceptionHandler üretir).
// code: makine için sabit kod (ör. CONFLICT, VERSION_CONFLICT, VALIDATION_ERROR);
// message: kullanıcıya gösterilebilecek Türkçe açıklama; fieldErrors: form alanı hataları.
export interface ApiErrorBody {
  timestamp?: string
  status: number
  code: string
  message: string
  fieldErrors?: { field: string; message: string }[] | null
  traceId?: string | null
}

// common/PageResponse<T>: sayfalı liste yanıtı. page 0 tabanlıdır (ilk sayfa 0).
export interface PageResponse<T> {
  items: T[]
  page: number
  size: number
  totalElements: number
}

// ---- Kimlik doğrulama (dto/AuthDtos, controller/AuthController) ----------------

// GET /auth/me ve giriş yanıtındaki kullanıcı özeti. guestId yalnız misafirde,
// staffId/hotelId yalnız personelde dolu (resepsiyonun hangi otele bağlı olduğu hotelId'dir).
export interface UserSummary {
  id: number
  email: string
  role: Role
  guestId: number | null
  staffId: number | null
  hotelId: number | null
  displayName: string
}

// POST /auth/login gövdesi.
export interface LoginRequest {
  email: string
  password: string
}

// POST /auth/register gövdesi. Backend doğrulamaları: ülke kodu 2 harf, parola 10–72
// yazdırılabilir ASCII karakter, doğum tarihi geçmişte (AuthDtos.RegisterRequest).
export interface RegisterRequest {
  firstName: string
  lastName: string
  documentType: DocumentType
  documentCountry: string
  documentNumber: string
  birthDate: string
  phone: string
  email: string
  password: string
}

// Giriş/kayıt yanıtı: accessToken = JWT; expiresIn saniye cinsinden geçerlilik süresi.
export interface AuthResponse {
  accessToken: string
  tokenType: string
  expiresIn: number
  user: UserSummary
}

// ---- Katalog (dto/CatalogDtos, controller/CatalogController — herkese açık) -----

// GET /hotels listesindeki tek otel. averageRating metin ("4.6") veya değerlendirme yoksa null.
export interface HotelSummary {
  id: number
  code: string
  name: string
  city: string
  coverImageUrl: string | null
  averageRating: string | null
  reviewCount: number
}

// Otel olanağı (amenities tablosu; ör. SPA, havuz). iconKey arayüzde simge seçmek için.
export interface Amenity {
  id: number
  code: string
  name: string
  iconKey: string | null
}

// GET /hotels/{id}: otel ayrıntısı. checkInTime/checkOutTime "14:00" gibi yerel saat metni.
export interface HotelDetail extends HotelSummary {
  address: string
  phone: string
  contactEmail: string
  description: string | null
  timezone: string
  checkInTime: string
  checkOutTime: string
  amenities: Amenity[]
  images: unknown[]
}

// GET /hotels/{id}/room-types: oda tipi. basePrice sezon fiyatı yoksa kullanılan taban fiyat.
export interface RoomTypeResponse {
  id: number
  hotelId: number
  code: string
  name: string
  capacity: number
  description: string | null
  basePrice: string
}

// Bir gecenin fiyatı (fn_night_prices fonksiyonu, V005: sezon fiyatı yoksa taban fiyat).
export interface NightPrice {
  nightDate: string
  unitPrice: string
}

// Müsaitlik aramasında bir oda tipi seçeneği: kaç oda boş, toplam oda tutarı ve gece gece fiyat.
export interface AvailabilityOption {
  roomTypeId: number
  roomTypeName: string
  capacity: number
  availableCount: number
  roomAmount: string
  nights: NightPrice[]
}

// GET /availability yanıtı (usp_find_available_rooms prosedürü, V005).
export interface AvailabilityResponse {
  hotelId: number
  checkInDate: string
  checkOutDate: string
  partySize: number
  serverTime: string
  options: AvailabilityOption[]
}

// ---- Rezervasyon (dto/ReservationDtos, dto/PaymentDtos) -------------------------

// POST /reservations gövdesi: usp_create_reservation_hold çağrılır, 30 dk'lık PENDING kayıt açılır.
export interface CreateReservationRequest {
  roomTypeId: number
  checkInDate: string
  checkOutDate: string
  partySize: number
  bookerGuestId?: number | null
}

// /me/reservations listesindeki satır.
export interface ReservationSummary {
  id: number
  reservationCode: string
  hotelId: number
  hotelName: string
  roomTypeName: string
  checkInDate: string
  checkOutDate: string
  partySize: number
  status: ReservationStatus
  roomAmount: string
}

// Konaklayan kişi (reservation_occupants tablosu).
export interface Occupant {
  position: number
  firstName: string
  lastName: string
  documentType: DocumentType
  documentCountry: string
  documentNumber: string
  birthDate: string
}

// GET /reservations/{id}: ayrıntı. Backend null alanları göndermez (@JsonInclude NON_NULL),
// bu yüzden isteğe bağlı alanlar "?" ile işaretli. version = row_version (hex metin),
// iyimser kilit için güncelleme isteklerinde geri gönderilir.
export interface ReservationResponse {
  id: number
  reservationCode: string
  hotelId: number
  hotelName: string
  roomTypeName: string
  checkInDate: string
  checkOutDate: string
  partySize: number
  status: ReservationStatus
  roomAmount: string
  holdExpiresAt?: string
  serverTime?: string
  confirmedAt?: string
  createdAt?: string
  nights?: NightPrice[]
  occupants?: Occupant[]
  version?: string
  roomNumber?: string
}

// GET /payment-methods: aktif demo ödeme yöntemleri (payment_methods tablosu).
export interface PaymentMethod {
  code: string
  name: string
}
