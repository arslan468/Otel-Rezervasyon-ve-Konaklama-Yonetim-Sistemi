// =============================================================================
// api/client.ts — tüm HTTP isteklerinin geçtiği tek kapı
// -----------------------------------------------------------------------------
// NE YAPAR?
//   1) Adres kurar: API_BASE_URL + "/api/v1" + yol + sorgu parametreleri.
//   2) Oturum açıksa "Authorization: Bearer <JWT>" başlığını ekler (backend'de
//      SecurityConfig'in OAuth2 Resource Server'ı bu başlığı doğrular).
//   3) Yanıtı JSON'a çevirir; hata durumunda backend'in ApiError gövdesini okuyup
//      tipli bir ApiError fırlatır. Ekranlar bu sayede 400/401/403/404/409'u ayırt eder
//      (sözleşme 11.5: "loading/error/empty/401/403/409 durumları ele alınır").
//   4) 401 gelirse (token süresi doldu / geçersiz) kayıtlı dinleyiciyi çağırır;
//      AuthProvider bu dinleyiciyle oturumu kapatıp kullanıcıyı giriş sayfasına yönlendirir.
// NEDEN axios DEĞİL fetch? Tarayıcıda yerleşik; ek bağımlılık yok, ihtiyacımız kadar basit.
// BAĞLANTILAR: api/auth.ts, api/hotels.ts, api/reservations.ts bu modülü kullanır;
// auth/AuthProvider.tsx setAuthToken ve setUnauthorizedHandler'ı çağırır.
// =============================================================================
import type { ApiErrorBody } from './types'

// Backend kök adresi. .env.example'daki VITE_API_URL; boşsa aynı köken kullanılır
// (geliştirmede Vite proxy'si /api'yi localhost:8080'e iletir). Sondaki "/" silinir ki
// "https://api.x/" + "/api/v1" çift eğik çizgi üretmesin.
export const API_BASE_URL: string = (import.meta.env.VITE_API_URL ?? '').replace(/\/+$/, '')

// Backend'deki tüm controller'lar /api/v1 altında (@RequestMapping("/api/v1...")).
const API_PREFIX = '/api/v1'

// -----------------------------------------------------------------------------
// ApiError: başarısız isteğin tipli hali.
// status 0 = ağ hatası (sunucuya hiç ulaşılamadı: Mac kapalı, tünel düşmüş, CORS reddi).
// erasableSyntaxOnly ayarı yüzünden "constructor(public status...)" kısa yazımı yerine
// alanlar açıkça tanımlanıp atanır.
// -----------------------------------------------------------------------------
export class ApiError extends Error {
  readonly status: number
  readonly code: string
  readonly fieldErrors: { field: string; message: string }[]
  readonly traceId: string | null

  constructor(status: number, code: string, message: string,
              fieldErrors: { field: string; message: string }[] = [], traceId: string | null = null) {
    super(message)
    this.name = 'ApiError'
    this.status = status
    this.code = code
    this.fieldErrors = fieldErrors
    this.traceId = traceId
  }

  // Formlarda "bu alanın hatası var mı?" sorusu için: RegisterPage alan altına mesaj yazar.
  fieldMessage(field: string): string | undefined {
    return this.fieldErrors.find((e) => e.field === field)?.message
  }
}

// -----------------------------------------------------------------------------
// Oturum durumu: token modül içinde tutulur. Kalıcı kopyası sessionStorage'dadır ve
// onu AuthProvider yönetir; burada yalnız isteklerde kullanılacak güncel değer var.
// -----------------------------------------------------------------------------
let authToken: string | null = null
let unauthorizedHandler: (() => void) | null = null

// AuthProvider giriş/çıkışta çağırır.
export function setAuthToken(token: string | null): void {
  authToken = token
}

// AuthProvider kayıt olur: oturum varken 401 gelirse oturum kapatılır.
export function setUnauthorizedHandler(handler: (() => void) | null): void {
  unauthorizedHandler = handler
}

// Sorgu parametresi değerleri: undefined/null/'' olanlar adrese hiç yazılmaz
// (ör. isteğe bağlı roomTypeId seçilmemişse "roomTypeId=" gönderilmez, backend 400 vermez).
export type QueryValue = string | number | boolean | null | undefined

export interface RequestOptions {
  method?: 'GET' | 'POST' | 'PUT' | 'DELETE'
  query?: Record<string, QueryValue>
  body?: unknown
  // AbortController sinyali: kullanıcı sayfadan ayrılınca yarım kalan istek iptal edilir
  // (useApi kancası kullanır), böylece eski yanıt yeni ekranın durumunu ezmez.
  signal?: AbortSignal
}

// Tam adresi üretir. URLSearchParams değerleri kodlar (boşluk, Türkçe karakter, &).
export function buildUrl(path: string, query?: Record<string, QueryValue>): string {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(query ?? {})) {
    if (value !== undefined && value !== null && value !== '') params.append(key, String(value))
  }
  const qs = params.toString()
  return `${API_BASE_URL}${API_PREFIX}${path}${qs ? `?${qs}` : ''}`
}

// Gövde ApiError biçiminde mi? (Spring'in kendi hata sayfası veya proxy HTML'i gelebilir.)
function isApiErrorBody(value: unknown): value is ApiErrorBody {
  return typeof value === 'object' && value !== null && 'code' in value && 'message' in value
}

// HTTP durumuna göre gövdesiz hatalar için yedek Türkçe mesaj.
function fallbackMessage(status: number): string {
  switch (status) {
    case 401: return 'Oturumunuzun süresi doldu. Lütfen yeniden giriş yapın.'
    case 403: return 'Bu işlem için yetkiniz yok.'
    case 404: return 'Aradığınız kayıt bulunamadı.'
    case 409: return 'Kayıt başka biri tarafından değiştirildi veya çakışma var. Sayfayı yenileyin.'
    default: return status >= 500 ? 'Sunucuda beklenmeyen bir hata oluştu.' : 'İstek işlenemedi.'
  }
}

// -----------------------------------------------------------------------------
// apiRequest: asıl istek fonksiyonu. T, beklenen yanıt tipidir (api/types.ts).
// -----------------------------------------------------------------------------
export async function apiRequest<T>(path: string, options: RequestOptions = {}): Promise<T> {
  const headers: Record<string, string> = { Accept: 'application/json' }
  if (options.body !== undefined) headers['Content-Type'] = 'application/json'
  // Token "sahibi" kaydedildiği andaki değerdir; 401 geldiğinde sadece o oturum kapatılır.
  const tokenUsed = authToken
  if (tokenUsed) headers.Authorization = `Bearer ${tokenUsed}`

  let response: Response
  try {
    response = await fetch(buildUrl(path, options.query), {
      method: options.method ?? 'GET',
      headers,
      body: options.body === undefined ? undefined : JSON.stringify(options.body),
      signal: options.signal,
    })
  } catch (err) {
    // İptal edilen istek hata değildir; çağıran taraf AbortError'u tanıyıp yok sayar.
    if (err instanceof DOMException && err.name === 'AbortError') throw err
    throw new ApiError(0, 'NETWORK_ERROR', 'Sunucuya ulaşılamadı. İnternet bağlantınızı veya sunucuyu kontrol edin.')
  }

  // 204 No Content: gövde yok (ör. ileride silme işlemleri).
  if (response.status === 204) return undefined as T

  // Gövde JSON değilse (ör. tünel hata sayfası) null kalır, aşağıda yedek mesaj kullanılır.
  const text = await response.text()
  let data: unknown = null
  if (text) {
    try { data = JSON.parse(text) } catch { data = null }
  }

  if (!response.ok) {
    // Oturumlu istekte 401 = token geçersiz/süresi dolmuş. Giriş formundaki 401 ise
    // "e-posta veya parola hatalı" demektir; o istekte token olmadığından dinleyici çağrılmaz.
    if (response.status === 401 && tokenUsed && unauthorizedHandler) unauthorizedHandler()
    if (isApiErrorBody(data)) {
      throw new ApiError(response.status, data.code, data.message, data.fieldErrors ?? [], data.traceId ?? null)
    }
    throw new ApiError(response.status, `HTTP_${response.status}`, fallbackMessage(response.status))
  }
  return data as T
}

// Kısa yollar: ekran kodunu okunur tutmak için.
export const api = {
  get: <T>(path: string, query?: Record<string, QueryValue>, signal?: AbortSignal) =>
    apiRequest<T>(path, { query, signal }),
  post: <T>(path: string, body?: unknown) => apiRequest<T>(path, { method: 'POST', body }),
  put: <T>(path: string, body?: unknown) => apiRequest<T>(path, { method: 'PUT', body }),
  // DELETE: gövde göndermez; iyimser kilit için okunan version sorgu parametresiyle gider
  // (?version=...). Backend 204 No Content döner, apiRequest bu durumda undefined verir.
  // Kullanan yer: api/admin.ts silme fonksiyonları -> AdminCatalogController @DeleteMapping.
  // "delete" JS'te ayrılmış kelime olduğu için nesne anahtarı "del" seçildi.
  del: <T = void>(path: string, query?: Record<string, QueryValue>) => apiRequest<T>(path, { method: 'DELETE', query }),
}

// Bir hatanın kullanıcıya gösterilecek metni. ApiError değilse genel mesaj.
export function errorMessage(err: unknown): string {
  if (err instanceof ApiError) return err.message
  return 'Beklenmeyen bir hata oluştu.'
}
