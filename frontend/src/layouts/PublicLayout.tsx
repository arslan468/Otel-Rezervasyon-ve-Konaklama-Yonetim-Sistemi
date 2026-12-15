// =============================================================================
// layouts/PublicLayout.tsx — herkese açık sayfaların ortak çerçevesi
// -----------------------------------------------------------------------------
// NE YAPAR? Üst menü (marka, Oteller, Müsaitlik, giriş/çıkış) + sayfa içeriği (<Outlet />)
// + alt bilgi. React Router iç içe rotalarda alt sayfayı <Outlet /> yerine çizer; böylece
// menü her sayfada tekrar yazılmaz ve sayfa geçişinde yeniden oluşturulmaz.
// Menünün sağ tarafı useAuth'a göre değişir: ziyaretçiye "Giriş / Kayıt ol",
// giriş yapana adı ve "Çıkış". NavLink, bulunulan sayfanın bağlantısına
// aria-current="page" ekler; CSS bunu alt çizgiyle vurgular.
// BAĞLANTI: router/AppRoutes.tsx bu yerleşimi kök rota olarak kullanır.
// =============================================================================
import { Link, NavLink, Outlet, useNavigate } from 'react-router'
import { useAuth } from '../auth/AuthContext'
import { Button } from '../components/Button'

export function PublicLayout() {
  const { user, logout } = useAuth()
  const navigate = useNavigate()

  // Çıkışta oturum temizlenir ve ana sayfaya dönülür (korumalı sayfada kalınmasın).
  function handleLogout() {
    logout()
    navigate('/', { replace: true })
  }

  return (
    <div className="layout">
      {/* Klavye kullanıcısı menüyü atlayıp doğrudan içeriğe geçebilsin. */}
      <a className="visually-hidden" href="#main">İçeriğe geç</a>
      <header className="site-header">
        <div className="container site-header__inner">
          <Link to="/" className="site-header__brand">Anadolu Hotels</Link>
          <nav className="site-header__nav" aria-label="Ana menü">
            {/* end: "/" yalnız tam ana sayfada aktif sayılsın, her alt sayfada değil. */}
            <NavLink to="/" end>Oteller</NavLink>
            <NavLink to="/search">Müsaitlik</NavLink>
            {/* Rol bazlı menü: misafire Rezervasyonlarım (14. gün). */}
            {user?.role === 'GUEST' && <NavLink to="/me/reservations">Rezervasyonlarım</NavLink>}
            {/* Personele resepsiyon paneli (yönetici de otel seçerek kullanır). */}
            {(user?.role === 'RECEPTION' || user?.role === 'ADMIN') && <NavLink to="/reception">Resepsiyon</NavLink>}
            {/* Yöneticiye yönetim paneli (15. gün). */}
            {user?.role === 'ADMIN' && <NavLink to="/admin">Yönetim</NavLink>}
          </nav>
          <div className="site-header__account">
            {user ? (
              <>
                <Link to="/account">{user.displayName}</Link>
                <Button variant="ghost" onClick={handleLogout}>Çıkış</Button>
              </>
            ) : (
              <>
                <Link to="/login">Giriş</Link>
                <Link to="/register">Kayıt ol</Link>
              </>
            )}
          </div>
        </div>
      </header>

      <main id="main" className="layout__main">
        <div className="container">
          <Outlet />
        </div>
      </main>

      <footer className="site-footer">
        <div className="container">
          {/* Ödemeler gerçek değildir: demo_payments tablosu, gerçek kart bilgisi alınmaz. */}
          Anadolu Hotels — Veritabanı Yönetim Sistemleri dersi projesi. Ödemeler demo amaçlıdır.
        </div>
      </footer>
    </div>
  )
}
