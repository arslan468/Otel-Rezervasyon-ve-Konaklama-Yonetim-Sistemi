// =============================================================================
// auth/AuthContext.ts — oturum bilgisinin React bağlamı (context) ve useAuth kancası
// -----------------------------------------------------------------------------
// NE YAPAR? Giriş yapmış kullanıcıyı (UserSummary) ve giriş/kayıt/çıkış fonksiyonlarını
// tüm bileşen ağacına dağıtır. Herhangi bir sayfa "const { user } = useAuth()" diyerek
// kimin giriş yaptığını ve rolünü öğrenir (ör. üst menüde ad gösterme, RequireRole).
// NEDEN AYRI DOSYA? Bağlam nesnesi ve kanca bileşen değildir; Vite'ın Fast Refresh'i
// bir dosyada yalnız bileşen olduğunda durumu koruyarak yenileyebilir. Sağlayıcı
// bileşen (AuthProvider.tsx) bu yüzden ayrı tutuldu.
// =============================================================================
import { createContext, useContext } from 'react'
import type { LoginRequest, RegisterRequest, UserSummary } from '../api/types'

// status:
//   'checking'  : sayfa yeni açıldı, sessionStorage'daki token /auth/me ile doğrulanıyor
//   'anonymous' : oturum yok (ziyaretçi)
//   'authenticated' : user dolu
export type AuthStatus = 'checking' | 'anonymous' | 'authenticated'

export interface AuthContextValue {
  status: AuthStatus
  user: UserSummary | null
  // Başarılıysa kullanıcıyı döner (giriş sonrası role göre yönlendirme için).
  login: (request: LoginRequest) => Promise<UserSummary>
  register: (request: RegisterRequest) => Promise<UserSummary>
  logout: () => void
}

// Varsayılan değer null: sağlayıcı dışında useAuth çağrılırsa hata fırlatılır (yanlış kullanım erken yakalanır).
export const AuthContext = createContext<AuthContextValue | null>(null)

export function useAuth(): AuthContextValue {
  const value = useContext(AuthContext)
  if (!value) throw new Error('useAuth yalnızca <AuthProvider> içinde kullanılabilir')
  return value
}

// Role göre giriş sonrası "ana sayfa" (14. gün güncellendi):
//   GUEST     -> Rezervasyonlarım
//   RECEPTION -> resepsiyon paneli (kendi oteli)
//   ADMIN     -> resepsiyon paneli (otel seçerek); yönetici paneli 15. gün eklenince oraya.
// switch tüm rolleri kapsadığı için TypeScript eksik rol olursa derleme hatası verir.
export function homePathFor(user: UserSummary): string {
  switch (user.role) {
    case 'GUEST': return '/me/reservations'
    case 'RECEPTION': return '/reception'
    case 'ADMIN': return '/reception'
  }
}
