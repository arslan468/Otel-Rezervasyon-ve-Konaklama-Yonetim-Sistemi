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
//   /account : giriş yapmış herkes (GUEST, RECEPTION, ADMIN)
// Sonraki günlerde eklenecekler (roadmap-18-gun.md):
//   Gün 14 : /me/reservations, /booking (GUEST) ve /reception/* (RECEPTION, ADMIN)
//   Gün 15 : /admin/* (ADMIN)
// Rota adları İngilizce (kod dili), ekrandaki metinler Türkçe (sözleşme 11.5).
// =============================================================================
import { Route, Routes } from 'react-router'
import { RequireRole } from '../auth/RequireRole'
import { PublicLayout } from '../layouts/PublicLayout'
import { AccountPage } from '../pages/AccountPage'
import { NotFoundPage } from '../pages/NotFoundPage'
import { AvailabilityPage } from '../pages/public/AvailabilityPage'
import { HomePage } from '../pages/public/HomePage'
import { HotelPage } from '../pages/public/HotelPage'
import { LoginPage } from '../pages/public/LoginPage'
import { RegisterPage } from '../pages/public/RegisterPage'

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
        {/* Hiçbir rotaya uymayan adres: 404 sayfası. */}
        <Route path="*" element={<NotFoundPage />} />
      </Route>
    </Routes>
  )
}
