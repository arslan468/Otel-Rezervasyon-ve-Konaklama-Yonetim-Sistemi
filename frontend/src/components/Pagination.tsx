// =============================================================================
// components/Pagination.tsx — önceki/sonraki sayfalama
// -----------------------------------------------------------------------------
// Sayfalı uç noktalar (PageResponse: items, page, size, totalElements) için ortak gezinme.
// page 0 tabanlıdır (backend ile aynı); ekranda kullanıcıya 1'den başlayarak gösterilir.
// totalElements backend'de ayrı bir COUNT(*) sorgusuyla hesaplanır.
// Kullanan ekranlar: Rezervasyonlarım, resepsiyon rezervasyon arama.
// =============================================================================
import { Button } from './Button'

interface PaginationProps {
  page: number
  size: number
  total: number
  onChange: (page: number) => void
}

export function Pagination({ page, size, total, onChange }: PaginationProps) {
  const pageCount = Math.max(1, Math.ceil(total / size))
  // Tek sayfalık listede gezinme düğmeleri gösterilmez.
  if (pageCount <= 1) return null
  return (
    <nav className="pagination" aria-label="Sayfalar">
      <Button variant="secondary" disabled={page === 0} onClick={() => onChange(page - 1)}>Önceki</Button>
      <span>{page + 1} / {pageCount} · {total} kayıt</span>
      <Button variant="secondary" disabled={page + 1 >= pageCount} onClick={() => onChange(page + 1)}>Sonraki</Button>
    </nav>
  )
}
