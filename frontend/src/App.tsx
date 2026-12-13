// =============================================================================
// App.tsx — uygulamanın kök bileşeni
// -----------------------------------------------------------------------------
// Sarmalama sırası önemlidir:
//   BrowserRouter  : adres çubuğunu dinler; useNavigate/useLocation bunun içinde çalışır.
//   AuthProvider   : oturum; RequireRole ve PublicLayout useAuth ile buna erişir.
//                    Router'ın içinde olması, ileride oturum olaylarında yönlendirme yapabilmesi içindir.
//   AppRoutes      : adres -> sayfa eşlemesi.
// =============================================================================
import { BrowserRouter } from 'react-router'
import { AuthProvider } from './auth/AuthProvider'
import { AppRoutes } from './router/AppRoutes'

export function App() {
  return (
    <BrowserRouter>
      <AuthProvider>
        <AppRoutes />
      </AuthProvider>
    </BrowserRouter>
  )
}
