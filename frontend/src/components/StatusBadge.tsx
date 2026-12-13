// =============================================================================
// components/StatusBadge.tsx — rezervasyon durumunu renkli etiketle gösterir
// -----------------------------------------------------------------------------
// reservations.status değerleri (V002 CHECK kısıtı) İngilizce koddur; kullanıcıya Türkçe
// karşılığı gösterilir. Renk tek başına anlam taşımasın diye (renk körlüğü) her zaman
// metin de yazılır. Stil: components.css .badge--<durum>.
// BAĞLANTI: Gün 14'te Rezervasyonlarım ve resepsiyon listeleri bu bileşeni kullanır.
// =============================================================================
import type { ReservationStatus } from '../api/types'

// Record<ReservationStatus, string>: yeni bir durum eklenip burada çevirisi unutulursa derleme hatası.
const LABELS: Record<ReservationStatus, string> = {
  PENDING: 'Ödeme bekliyor',
  CONFIRMED: 'Onaylandı',
  CHECKED_IN: 'Konaklıyor',
  COMPLETED: 'Tamamlandı',
  CANCELLED: 'İptal edildi',
  EXPIRED: 'Süresi doldu',
  NO_SHOW: 'Gelmedi',
}

export function StatusBadge({ status }: { status: ReservationStatus }) {
  return <span className={`badge badge--${status.toLowerCase()}`}>{LABELS[status]}</span>
}
