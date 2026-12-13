// =============================================================================
// auth/AuthProvider.tsx — oturumu yöneten sağlayıcı bileşen
// -----------------------------------------------------------------------------
// NE YAPAR?
//   - Giriş/kayıtta backend'den gelen JWT'yi sessionStorage'a yazar ve api/client.ts'e verir.
//   - Sayfa yenilenince sessionStorage'daki token'ı geri yükler ve GET /auth/me ile
//     hâlâ geçerli olduğunu doğrular (hesap pasifleşmiş veya token süresi dolmuş olabilir).
//   - Oturumlu bir istek 401 alırsa oturumu kapatır (client.ts setUnauthorizedHandler).
// NEDEN sessionStorage (localStorage değil)? Sözleşme 11.5 kararı: sekme kapanınca oturum
// biter; ortak bilgisayarda (sunum, laboratuvar) token kalıcı kalmaz. Ayrıca token'ın
// son kullanma anı da saklanır, süresi geçmiş token hiç gönderilmez.
// GÜVENLİK NOTU: Token'ı JavaScript okuyabildiği için XSS'e karşı React'in otomatik
// kaçışlaması önemlidir; kodda dangerouslySetInnerHTML kullanılmaz.
// BAĞLANTILAR: AuthContext.ts (useAuth), api/auth.ts, api/client.ts, App.tsx (en dışta sarar).
// =============================================================================
import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react'
import { fetchMe, login as loginApi, register as registerApi } from '../api/auth'
import { setAuthToken, setUnauthorizedHandler } from '../api/client'
import type { AuthResponse, LoginRequest, RegisterRequest, UserSummary } from '../api/types'
import { AuthContext, type AuthContextValue, type AuthStatus } from './AuthContext'

// sessionStorage anahtarı; başka uygulamalarla çakışmasın diye proje önekiyle.
const STORAGE_KEY = 'anadolu-hotels.session'

// Saklanan oturum: token + bitiş zamanı (epoch ms) + son bilinen kullanıcı.
interface StoredSession {
  token: string
  expiresAt: number
  user: UserSummary
}

// sessionStorage'dan oku; bozuk JSON veya süresi geçmişse null (ve kaydı sil).
function readSession(): StoredSession | null {
  try {
    const raw = sessionStorage.getItem(STORAGE_KEY)
    if (!raw) return null
    const parsed = JSON.parse(raw) as StoredSession
    if (!parsed.token || parsed.expiresAt <= Date.now()) {
      sessionStorage.removeItem(STORAGE_KEY)
      return null
    }
    return parsed
  } catch {
    sessionStorage.removeItem(STORAGE_KEY)
    return null
  }
}

// Modül yüklenirken bir kez okunur; ilk render'da token client'a hemen verilir ki
// ilk istekler (ör. /auth/me) Authorization başlığıyla gitsin.
const initialSession = readSession()
setAuthToken(initialSession?.token ?? null)

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<UserSummary | null>(initialSession?.user ?? null)
  // Kayıtlı oturum varsa önce doğrulanır ('checking'), yoksa doğrudan ziyaretçi.
  const [status, setStatus] = useState<AuthStatus>(initialSession ? 'checking' : 'anonymous')

  // Oturumu kapat: bellek + sessionStorage + client token'ı temizlenir.
  const logout = useCallback(() => {
    sessionStorage.removeItem(STORAGE_KEY)
    setAuthToken(null)
    setUser(null)
    setStatus('anonymous')
  }, [])

  // Giriş/kayıt yanıtını oturuma çevir. expiresIn saniyedir (JwtTokenService; application.yml app.jwt.ttl-minutes = 60 dk).
  const startSession = useCallback((response: AuthResponse): UserSummary => {
    const session: StoredSession = {
      token: response.accessToken,
      expiresAt: Date.now() + response.expiresIn * 1000,
      user: response.user,
    }
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify(session))
    setAuthToken(session.token)
    setUser(response.user)
    setStatus('authenticated')
    return response.user
  }, [])

  // 401 dinleyicisi: herhangi bir oturumlu istek 401 alırsa oturum kapanır.
  useEffect(() => {
    setUnauthorizedHandler(logout)
    return () => setUnauthorizedHandler(null)
  }, [logout])

  // Açılışta kayıtlı token'ı /auth/me ile doğrula; güncel kullanıcı bilgisini al
  // (ör. yönetici ad soyadı değiştirdiyse). Hata 401 ise handler zaten çıkış yaptırır;
  // ağ hatasında ise kayıtlı bilgiyle devam edilir (sunucu geçici kapalı olabilir).
  useEffect(() => {
    if (!initialSession) return
    const controller = new AbortController()
    fetchMe(controller.signal)
      .then((me) => {
        setUser(me)
        setStatus('authenticated')
        sessionStorage.setItem(STORAGE_KEY, JSON.stringify({ ...initialSession, user: me }))
      })
      .catch(() => {
        if (controller.signal.aborted) return
        // 401'de logout çalıştı ve kayıt silindi; değilse kayıtlı oturumla devam.
        setStatus(sessionStorage.getItem(STORAGE_KEY) ? 'authenticated' : 'anonymous')
      })
    return () => controller.abort()
  }, [])

  // Token süresi dolunca kullanıcı bir istek atmasa da çıkış yapılsın diye zamanlayıcı.
  useEffect(() => {
    if (status !== 'authenticated') return
    const session = readSession()
    if (!session) { logout(); return }
    const timer = window.setTimeout(logout, session.expiresAt - Date.now())
    return () => window.clearTimeout(timer)
  }, [status, logout])

  const login = useCallback(
    async (request: LoginRequest) => startSession(await loginApi(request)), [startSession])
  const register = useCallback(
    async (request: RegisterRequest) => startSession(await registerApi(request)), [startSession])

  // useMemo: değer nesnesi yalnız içerik değişince yenilenir; tüm alt ağaç gereksiz yere çizilmez.
  const value = useMemo<AuthContextValue>(
    () => ({ status, user, login, register, logout }), [status, user, login, register, logout])

  return <AuthContext value={value}>{children}</AuthContext>
}
