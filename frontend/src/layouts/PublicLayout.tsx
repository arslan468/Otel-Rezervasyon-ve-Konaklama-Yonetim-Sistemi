// =============================================================================
// layouts/PublicLayout.tsx — tüm sayfaların ortak çerçevesi (üst menü + içerik + alt bilgi)
// -----------------------------------------------------------------------------
// NE YAPAR? Üst menü (marka, Oteller, Müsaitlik, role göre paneller, hesap) + sayfa içeriği
// (<Outlet />) + alt bilgi. React Router iç içe rotalarda alt sayfayı <Outlet /> yerine çizer;
// böylece menü her sayfada tekrar yazılmaz ve sayfa geçişinde yeniden oluşturulmaz.
//
// MODERN ARAYÜZ (17 Ara) eklemeleri:
//   - Yapışkan "cam" menü: sayfa 12px'ten fazla kaydırılınca .site-header--scrolled sınıfı
//     eklenir; CSS arka planı bulanık (backdrop-filter) ve gölgeli yapar.
//   - Ana sayfada menü fotoğrafın üzerinde saydam başlar (.site-header--overlay), kaydırınca
//     koyulaşır. Diğer sayfalarda her zaman koyu.
//   - Telefonda hamburger düğmesi: menü açılır/kapanır (aria-expanded ile ekran okuyucuya
//     durum bildirilir). Sayfa değişince menü kendiliğinden kapanır.
//   - Sayfa geçiş animasyonu: <div key=...> adresin ilk bölümü değişince yeniden oluşur;
//     CSS'teki .page-transition animasyonu (yukarı kayarak belirme) yeniden oynar.
//   - Kullanıcı adı baş harfli yuvarlak "avatar" ve rol etiketi (Misafir/Resepsiyon/Yönetici).
//
// Menünün sağ tarafı useAuth'a göre değişir: ziyaretçiye "Giriş / Kayıt ol", giriş yapana
// adı ve "Çıkış". NavLink bulunulan sayfanın bağlantısına aria-current="page" ekler; CSS bunu
// altın renkli alt çizgiyle vurgular.
// BAĞLANTI: router/AppRoutes.tsx bu yerleşimi kök rota olarak kullanır; roller
// auth/AuthContext (UserSummary.role: GUEST/RECEPTION/ADMIN).
// =============================================================================
import { useEffect, useState } from 'react'
import { Link, NavLink, Outlet, useLocation, useNavigate } from 'react-router'
import type { Role } from '../api/types'
import { useAuth } from '../auth/AuthContext'

// Rol kodunun ekranda görünen Türkçe adı (backend rol kodlarını İngilizce gönderir).
const ROLE_LABEL: Record<Role, string> = { GUEST: 'Misafir', RECEPTION: 'Resepsiyon', ADMIN: 'Yönetici' }

// "Ayşe Yılmaz" -> "AY": avatar dairesindeki baş harfler.
function initials(name: string): string {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0]!.toLocaleUpperCase('tr')).join('')
}

export function PublicLayout() {
  const { user, logout } = useAuth()
  const navigate = useNavigate()
  const { pathname } = useLocation()
  const [scrolled, setScrolled] = useState(false)
  const [menuOpen, setMenuOpen] = useState(false)
  // Ana sayfada hero fotoğrafı menünün altına uzanır; menü orada saydam başlar.
  const isHome = pathname === '/'

  // Kaydırma durumunu izler. passive: true -> tarayıcı kaydırmayı bu dinleyiciyi beklemeden
  // yapar (akıcı kaydırma). Temizlikte dinleyici kaldırılır.
  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 12)
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    return () => window.removeEventListener('scroll', onScroll)
  }, [])

  // Adres değişince: mobil menüyü kapat ve sayfanın en üstüne dön (yeni sayfa baştan okunur).
  useEffect(() => {
    setMenuOpen(false)
    window.scrollTo({ top: 0 })
  }, [pathname])

  // Çıkışta oturum temizlenir ve ana sayfaya dönülür (korumalı sayfada kalınmasın).
  function handleLogout() {
    logout()
    navigate('/', { replace: true })
  }

  const headerClass = [
    'site-header',
    scrolled && 'site-header--scrolled',
    isHome && !scrolled && !menuOpen && 'site-header--overlay',
    menuOpen && 'site-header--open',
  ].filter(Boolean).join(' ')

  return (
    <div className={['layout', isHome && 'layout--home'].filter(Boolean).join(' ')}>
      {/* Klavye kullanıcısı menüyü atlayıp doğrudan içeriğe geçebilsin. */}
      <a className="skip-link" href="#main">İçeriğe geç</a>
      <header className={headerClass}>
        <div className="container site-header__inner">
          <Link to="/" className="brand" aria-label="Anadolu Hotels ana sayfa">
            {/* Basit SVG logo: kubbe + kemer; dosya indirmez, renk CSS'ten (currentColor). */}
            <svg className="brand__mark" viewBox="0 0 32 32" aria-hidden="true">
              <path d="M4 28V15a12 12 0 0 1 24 0v13" fill="none" stroke="currentColor" strokeWidth="2.4" />
              <path d="M11 28v-8a5 5 0 0 1 10 0v8" fill="none" stroke="currentColor" strokeWidth="2.4" />
              <circle cx="16" cy="5" r="1.8" fill="currentColor" />
            </svg>
            <span className="brand__text">Anadolu<span>Hotels</span></span>
          </Link>

          {/* Hamburger düğmesi yalnız dar ekranda görünür (CSS). aria-controls menünün id'si. */}
          <button
            type="button"
            className="nav-toggle"
            aria-expanded={menuOpen}
            aria-controls="primary-nav"
            aria-label={menuOpen ? 'Menüyü kapat' : 'Menüyü aç'}
            onClick={() => setMenuOpen((open) => !open)}
          >
            <span /><span /><span />
          </button>

          <div id="primary-nav" className="site-header__menu">
            <nav className="site-header__nav" aria-label="Ana menü">
              {/* end: "/" yalnız tam ana sayfada aktif sayılsın, her alt sayfada değil. */}
              <NavLink to="/" end>Oteller</NavLink>
              <NavLink to="/search">Müsaitlik</NavLink>
              {/* Rol bazlı menü: misafire Rezervasyonlarım. */}
              {user?.role === 'GUEST' && <NavLink to="/me/reservations">Rezervasyonlarım</NavLink>}
              {/* Personele resepsiyon paneli (yönetici de otel seçerek kullanır). */}
              {(user?.role === 'RECEPTION' || user?.role === 'ADMIN') && <NavLink to="/reception">Resepsiyon</NavLink>}
              {/* Yöneticiye yönetim paneli. */}
              {user?.role === 'ADMIN' && <NavLink to="/admin">Yönetim</NavLink>}
            </nav>

            <div className="site-header__account">
              {user ? (
                <>
                  <Link to="/account" className="user-chip" title="Hesabım">
                    <span className="user-chip__avatar" aria-hidden="true">{initials(user.displayName)}</span>
                    <span className="user-chip__text">
                      <span className="user-chip__name">{user.displayName}</span>
                      <span className="user-chip__role">{ROLE_LABEL[user.role]}</span>
                    </span>
                  </Link>
                  <button type="button" className="btn btn--glass btn--sm" onClick={handleLogout}>Çıkış</button>
                </>
              ) : (
                <>
                  <Link to="/login" className="btn btn--glass btn--sm">Giriş</Link>
                  <Link to="/register" className="btn btn--primary btn--sm">Kayıt ol</Link>
                </>
              )}
            </div>
          </div>
        </div>
      </header>

      <main id="main" className="layout__main">
        {/* key: adresin ilk bölümü ("/", "hotels", "reception"...) değişince kap yeniden oluşur ve
            giriş animasyonu tekrar oynar. Tam adres değil ilk bölüm: resepsiyon/yönetim sekmeleri
            arasında geçerken üst panel (ReceptionLayout) yeniden kurulmasın, seçili otel ve
            otel listesi korunsun. */}
        <div key={pathname.split('/')[1] ?? ''} className="container page-transition">
          <Outlet />
        </div>
      </main>

      <footer className="site-footer">
        <div className="container site-footer__grid">
          <div>
            <p className="site-footer__brand">Anadolu Hotels</p>
            <p>İstanbul, Ankara, Sivas ve Çankırı’da dört otel; tek rezervasyon sistemi.</p>
          </div>
          <nav aria-label="Alt menü" className="site-footer__links">
            <Link to="/">Oteller</Link>
            <Link to="/search">Müsaitlik ara</Link>
            {!user && <Link to="/login">Giriş yap</Link>}
          </nav>
          <div className="site-footer__note">
            {/* Ödemeler gerçek değildir: demo_payments tablosu, gerçek kart bilgisi alınmaz. */}
            <p>Veritabanı Yönetim Sistemleri dersi projesi. Ödemeler demo amaçlıdır.</p>
            {/* Fotoğraflar Unsplash lisanslı ve temsilidir (media/images.ts, docs/gorsel-kaynaklari.md). */}
            <p>Görseller temsilidir: <a href="https://unsplash.com/license" target="_blank" rel="noreferrer">Unsplash</a></p>
          </div>
        </div>
      </footer>
    </div>
  )
}
