// =============================================================================
// router/AppRoutes.tsx — adres (URL) -> sayfa eşlemesi
// -----------------------------------------------------------------------------
// NE YAPAR? Hangi adreste hangi sayfanın çizileceğini tanımlar. Tüm sayfalar PublicLayout
// içinde (ortak menü).
// Herkese açık (13. gün, Efe):
//   /            : otel listesi (HomePage)
//   /hotels/:id  : otel ayrıntısı ve oda tipleri (HotelPage)
//   /search      : müsaitlik arama; değerler adreste (?hotelId=&checkIn=...) (AvailabilityPage)
//   /login, /register : giriş ve misafir kaydı
// Korumalı sayfalar <RequireRole> ile sarılır:
//   /account                 : giriş yapmış herkes (GUEST, RECEPTION, ADMIN)
//   /me/reservations         : misafirin rezervasyon listesi (GUEST, 14. gün)
//   /me/reservations/:id     : ayrıntı, ödeme, iptal, kişiler (GUEST, 14. gün)
// Rezervasyon oluşturma ayrı sayfa değil: müsaitlik sonucundaki "Rezervasyon yap" düğmesi.
//   /reception/*             : resepsiyon (RECEPTION, ADMIN; 14. gün). ReceptionLayout otel
//                              kapsamını ve alt sekmeleri sağlar; alt rotalar:
//        (index) bugün · reservations · reservations/:id · rooms · cleaning
//   /admin/*                 : yönetici paneli (ADMIN; 15. gün). AdminLayout sekmeleri;
//        (index) raporlar · catalog · staff · audit
// Backend aynı kuralı kendisi de uygular: /api/v1/me/** yalnız GUEST (SecurityConfig).
// Rota adları İngilizce (kod dili), ekrandaki metinler Türkçe (sözleşme 11.5).
// =============================================================================
import { lazy, Suspense } from 'react'
import { Route, Routes } from 'react-router'
import { RequireRole } from '../auth/RequireRole'
import { AdminLayout } from '../layouts/AdminLayout'
import { PublicLayout } from '../layouts/PublicLayout'
import { ReceptionLayout } from '../layouts/ReceptionLayout'
import { AccountPage } from '../pages/AccountPage'
import { MyReservationsPage } from '../pages/guest/MyReservationsPage'
import { ReservationDetailPage } from '../pages/guest/ReservationDetailPage'
import { LoadingState } from '../components/LoadingState'
import { NotFoundPage } from '../pages/NotFoundPage'
import { AuditLogPage } from '../pages/admin/AuditLogPage'
import { CatalogPage } from '../pages/admin/CatalogPage'
import { StaffPage } from '../pages/admin/StaffPage'
import { AvailabilityPage } from '../pages/public/AvailabilityPage'
import { HomePage } from '../pages/public/HomePage'
import { HotelPage } from '../pages/public/HotelPage'
import { LoginPage } from '../pages/public/LoginPage'
import { RegisterPage } from '../pages/public/RegisterPage'
import { CleaningPage } from '../pages/reception/CleaningPage'
import { ReceptionReservationPage } from '../pages/reception/ReceptionReservationPage'
import { ReservationSearchPage } from '../pages/reception/ReservationSearchPage'
import { RoomsPage } from '../pages/reception/RoomsPage'
import { TodayPage } from '../pages/reception/TodayPage'

// Raporlar sayfası "tembel" (lazy) yüklenir: grafik kütüphanesi Recharts büyük (~450 kB) ve
// yalnız yönetici kullanır. Vite bu import'u ayrı bir JS dosyasına böler; misafirin indirdiği
// ana paket küçük kalır, dosya yalnız /admin açılınca indirilir.
const ReportsPage = lazy(() => import('../pages/admin/ReportsPage').then((m) => ({ default: m.ReportsPage })))

export function AppRoutes() {
  return (
    <Routes>
      {/* Yol vermeden yazılan "layout route": alt rotalar PublicLayout'un <Outlet />'ine çizilir. */}
      <Route element={<PublicLayout />}>
        {/* index: üst rotanın ("/") kendisi açıldığında çizilen sayfa. */}
        <Route index element={<HomePage />} />
        {/* ":id" yol parametresi; HotelPage useParams() ile okur. */}
        <Route path="/hotels/:id" element={<HotelPage />} />
        <Route path="/search" element={<AvailabilityPage />} />
        <Route path="/login" element={<LoginPage />} />
        <Route path="/register" element={<RegisterPage />} />
        <Route path="/account" element={<RequireRole><AccountPage /></RequireRole>} />
        <Route path="/me/reservations" element={<RequireRole roles={['GUEST']}><MyReservationsPage /></RequireRole>} />
        <Route path="/me/reservations/:id" element={<RequireRole roles={['GUEST']}><ReservationDetailPage /></RequireRole>} />
        {/* Resepsiyon: tek RequireRole tüm alt rotaları korur (iç içe rota). */}
        <Route path="/reception" element={<RequireRole roles={['RECEPTION', 'ADMIN']}><ReceptionLayout /></RequireRole>}>
          <Route index element={<TodayPage />} />
          <Route path="reservations" element={<ReservationSearchPage />} />
          <Route path="reservations/:id" element={<ReceptionReservationPage />} />
          <Route path="rooms" element={<RoomsPage />} />
          <Route path="cleaning" element={<CleaningPage />} />
        </Route>
        {/* Yönetici paneli: yalnız ADMIN. */}
        <Route path="/admin" element={<RequireRole roles={['ADMIN']}><AdminLayout /></RequireRole>}>
          <Route index element={<Suspense fallback={<LoadingState label="Raporlar yükleniyor…" />}><ReportsPage /></Suspense>} />
          <Route path="catalog" element={<CatalogPage />} />
          <Route path="staff" element={<StaffPage />} />
          <Route path="audit" element={<AuditLogPage />} />
        </Route>
        {/* Hiçbir rotaya uymayan adres: 404 sayfası. */}
        <Route path="*" element={<NotFoundPage />} />
      </Route>
    </Routes>
  )
}
