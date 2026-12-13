// =============================================================================
// pages/NotFoundPage.tsx — tanımsız adresler için 404 sayfası
// -----------------------------------------------------------------------------
// AppRoutes'taki path="*" rotası, hiçbir rotaya uymayan adreste bunu çizer. Cloudflare
// Pages'teki public/_redirects her adresi index.html'e yönlendirdiği için sunucu 404
// vermez; "bulunamadı" kararını istemci tarafı yönlendirici verir.
// =============================================================================
import { Link } from 'react-router'
import { EmptyState } from '../components/EmptyState'

export function NotFoundPage() {
  return (
    <EmptyState
      title="Sayfa bulunamadı"
      message="Aradığınız adres taşınmış veya hiç var olmamış olabilir."
      action={<Link to="/" className="btn btn--primary">Otellere dön</Link>}
    />
  )
}
