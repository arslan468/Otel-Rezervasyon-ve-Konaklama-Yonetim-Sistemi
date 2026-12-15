// =============================================================================
// components/StatTile.tsx — rapor özet kartı (tek büyük sayı + açıklama)
// -----------------------------------------------------------------------------
// Tek bir değeri vurgulamak için grafik yerine sayı kartı kullanılır: "doluluk %78" bir
// çubuk grafikle değil, büyük rakamla en hızlı okunur. value metin olarak gelir
// (para Money ile, yüzde "78,45 %" gibi) ve ekran okuyucu için tek bir <p> içinde okunur.
// Kullanan: pages/admin/ReportsPage.tsx.
// =============================================================================
import type { ReactNode } from 'react'

export function StatTile({ label, value, detail }: { label: string; value: ReactNode; detail?: string }) {
  return (
    <div className="stat-tile">
      <p className="stat-tile__label">{label}</p>
      <p className="stat-tile__value">{value}</p>
      {detail && <p className="stat-tile__detail">{detail}</p>}
    </div>
  )
}
