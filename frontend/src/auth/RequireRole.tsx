// =============================================================================
// auth/RequireRole.tsx — rol korumalı sayfa sarmalayıcısı
// -----------------------------------------------------------------------------
// NE YAPAR? İçindeki sayfayı yalnız izin verilen rollere gösterir:
//   - oturum doğrulanıyorsa      -> yükleniyor göstergesi
//   - giriş yapılmamışsa (401)   -> /login'e yönlendirir; dönüş adresi "next" parametresinde
//   - rol uymuyorsa (403)        -> "yetkiniz yok" ekranı
// ÖNEMLİ: Bu yalnızca KULLANICI DENEYİMİ içindir. Asıl güvenlik backend'dedir:
// SecurityConfig her /api/v1/reception/** ve /admin/** isteğinde rolü JWT'den tekrar
// denetler. Biri tarayıcıda bu kontrolü atlasa bile veri alamaz (403 döner).
// BAĞLANTI: router/AppRoutes.tsx korumalı rotaları bununla sarar.
// =============================================================================
import type { ReactNode } from 'react'
import { Navigate, useLocation } from 'react-router'
import type { Role } from '../api/types'
import { ErrorNotice } from '../components/ErrorNotice'
import { LoadingState } from '../components/LoadingState'
import { useAuth } from './AuthContext'

interface RequireRoleProps {
  // İzin verilen roller; boş bırakılırsa giriş yapmış herkes girebilir.
  roles?: Role[]
  children: ReactNode
}

export function RequireRole({ roles, children }: RequireRoleProps) {
  const { status, user } = useAuth()
  const location = useLocation()

  if (status === 'checking') return <LoadingState label="Oturum doğrulanıyor…" />

  if (!user) {
    // Girişten sonra kullanıcının istediği sayfaya geri dönebilmesi için mevcut adres saklanır.
    const next = encodeURIComponent(location.pathname + location.search)
    return <Navigate to={`/login?next=${next}`} replace />
  }

  if (roles && roles.length > 0 && !roles.includes(user.role)) {
    return (
      <ErrorNotice
        title="Bu sayfaya erişim yetkiniz yok (403)"
        message="Bu ekran farklı bir kullanıcı rolü için. Doğru hesapla giriş yaptığınızdan emin olun."
      />
    )
  }

  return <>{children}</>
}
