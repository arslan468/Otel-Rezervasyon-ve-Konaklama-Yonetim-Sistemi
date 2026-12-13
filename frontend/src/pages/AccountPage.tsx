// =============================================================================
// pages/AccountPage.tsx — giriş yapmış kullanıcının hesap özeti
// -----------------------------------------------------------------------------
// NE YAPAR? GET /auth/me'den gelen (AuthProvider'da tutulan) bilgiyi gösterir: ad, e-posta,
// rol ve personelse bağlı olduğu otel numarası. Rol korumalı yönlendirmenin (RequireRole)
// çalıştığını göstermek için ilk korumalı sayfadır; Gün 14–15'te misafir rezervasyonları,
// resepsiyon ve yönetici panelleri buraya bağlantı olarak eklenecek.
// =============================================================================
import type { Role } from '../api/types'
import { useAuth } from '../auth/AuthContext'

// Rol kodlarının Türkçe karşılığı (user_accounts.role CHECK değerleri).
const ROLE_LABELS: Record<Role, string> = {
  GUEST: 'Misafir',
  RECEPTION: 'Resepsiyon',
  ADMIN: 'Yönetici',
}

export function AccountPage() {
  // RequireRole içinde çizildiği için user burada her zaman dolu; yine de tip güvenliği için kontrol.
  const { user } = useAuth()
  if (!user) return null

  return (
    <section>
      <header className="page-header">
        <h1>Hesabım</h1>
        <p>Oturum bilgileriniz sunucudan (GET /api/v1/auth/me) doğrulanarak gösterilir.</p>
      </header>
      <dl className="card">
        <dt>Ad Soyad</dt>
        <dd>{user.displayName}</dd>
        <dt>E-posta</dt>
        <dd>{user.email}</dd>
        <dt>Rol</dt>
        <dd>{ROLE_LABELS[user.role]}</dd>
        {/* hotelId yalnız resepsiyon personelinde dolu: hangi otelin verisini görebileceğini belirler. */}
        {user.hotelId !== null && (<><dt>Bağlı otel</dt><dd>#{user.hotelId}</dd></>)}
      </dl>
    </section>
  )
}
