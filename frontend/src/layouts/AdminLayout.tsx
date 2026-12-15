// =============================================================================
// layouts/AdminLayout.tsx — yönetici paneli çerçevesi (/admin/*)
// -----------------------------------------------------------------------------
// Yalnız ADMIN rolüne açıktır (AppRoutes'ta RequireRole; backend'de /api/v1/admin/**
// hasRole ADMIN). Üstte başlık, altında sekmeler; seçili alt sayfa <Outlet /> yerine çizilir.
// Sekmeler: Raporlar (15. gün, Alp) ve yönetim ekranları (katalog, personel, işlem geçmişi).
// Resepsiyon ekranlarına yönetici ayrıca üst menüdeki "Resepsiyon" bağlantısıyla gider.
// =============================================================================
import { NavLink, Outlet } from 'react-router'

export function AdminLayout() {
  return (
    <section>
      <header className="page-header">
        <h1>Yönetim</h1>
        <p>Dört otelin raporları ve tanımları. Değişiklikler işlem geçmişine kaydedilir.</p>
      </header>
      <nav className="tabs" aria-label="Yönetim menüsü">
        <NavLink to="/admin" end>Raporlar</NavLink>
      </nav>
      <Outlet />
    </section>
  )
}
