// =============================================================================
// layouts/AdminLayout.tsx — yönetici paneli çerçevesi (/admin/*)
// -----------------------------------------------------------------------------
// Yalnız ADMIN rolüne açıktır (AppRoutes'ta RequireRole; backend'de /api/v1/admin/**
// hasRole ADMIN). Üstte başlık, altında sekmeler; seçili alt sayfa <Outlet /> yerine çizilir.
// Sekmeler: Raporlar (15. gün, Alp); Katalog, Personel, İşlem geçmişi (15. gün, Efe).
// Resepsiyon ekranlarına yönetici ayrıca üst menüdeki "Resepsiyon" bağlantısıyla gider.
// =============================================================================
import { NavLink, Outlet } from 'react-router'

export function AdminLayout() {
  return (
    <section>
      {/* panel-hero: koyu degrade panel başlığı (modern arayüz, styles/components.css). */}
      <header className="page-header panel-hero">
        <h1>Yönetim</h1>
        <p>Dört otelin raporları, tanımları ve personeli. Rezervasyon ve ödeme değişiklikleri işlem geçmişinde izlenir.</p>
      </header>
      <nav className="tabs" aria-label="Yönetim menüsü">
        <NavLink to="/admin" end>Raporlar</NavLink>
        <NavLink to="/admin/catalog">Katalog</NavLink>
        <NavLink to="/admin/staff">Personel</NavLink>
        <NavLink to="/admin/audit">İşlem geçmişi</NavLink>
      </nav>
      <Outlet />
    </section>
  )
}
