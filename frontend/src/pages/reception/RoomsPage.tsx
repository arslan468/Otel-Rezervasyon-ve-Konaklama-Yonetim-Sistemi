// =============================================================================
// pages/reception/RoomsPage.tsx — oda panosu (kat kat oda durumu)
// -----------------------------------------------------------------------------
// NE YAPAR? GET /reception/rooms -> vw_room_operational_status (V009). Odalar kata göre
// gruplanır, her oda durum rengiyle kutu olarak çizilir:
//   AVAILABLE (boş, hazır) · OCCUPIED (dolu) · CLEANING (temizlik bekliyor/sürüyor) · MAINTENANCE (bakımda)
// SALT OKUNUR: Oda durumunu bu ekran değiştirmez. Durumlar trigger'larla değişir
// (check-in -> OCCUPIED, check-out -> CLEANING, temizlik DONE -> AVAILABLE); bakım aç/kapa
// yönetici ekranındadır (15. gün). "Tek sahip" kuralı: aynı alanı iki yer yazmaz.
// Üstteki sayaçlar duruma göre oda sayısını verir (ör. sabah kaç oda satılabilir).
// =============================================================================
import { formatDateTime } from '../../api/format'
import { fetchRooms, type RoomBoardItem, type RoomStatus } from '../../api/reception'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { useReceptionHotel } from '../../layouts/ReceptionLayout'

// Durum kodu -> Türkçe etiket (renk app.css'te .room--<durum>).
export const ROOM_STATUS_LABELS: Record<RoomStatus, string> = {
  AVAILABLE: 'Boş', OCCUPIED: 'Dolu', CLEANING: 'Temizlikte', MAINTENANCE: 'Bakımda',
}

export function RoomsPage() {
  const { queryHotelId, hotelId } = useReceptionHotel()
  const { state, reload } = useApi((signal) => fetchRooms(queryHotelId, signal), [hotelId])

  if (state.status === 'loading') return <LoadingState label="Oda panosu yükleniyor…" />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={reload} />
  if (state.data.length === 0) return <EmptyState title="Bu otelde tanımlı oda yok" />

  // Kat numarasına göre gruplama: Map ekleme sırasını korur; katlar sıralanır.
  const floors = new Map<number, RoomBoardItem[]>()
  for (const room of state.data) floors.set(room.floorNumber, [...(floors.get(room.floorNumber) ?? []), room])
  const sortedFloors = [...floors.entries()].sort(([a], [b]) => a - b)
  // Durum sayaçları.
  const counts = state.data.reduce<Record<RoomStatus, number>>(
    (acc, r) => ({ ...acc, [r.status]: acc[r.status] + 1 }), { AVAILABLE: 0, OCCUPIED: 0, CLEANING: 0, MAINTENANCE: 0 })

  return (
    <div className="stack">
      <div className="section-header">
        <p className="room-legend">
          {(Object.keys(ROOM_STATUS_LABELS) as RoomStatus[]).map((s) => (
            <span key={s} className={`room-chip room--${s.toLowerCase()}`}>{ROOM_STATUS_LABELS[s]}: {counts[s]}</span>
          ))}
        </p>
        <Button variant="secondary" onClick={reload}>Yenile</Button>
      </div>
      {sortedFloors.map(([floor, rooms]) => (
        <section key={floor}>
          <h3>{floor}. kat</h3>
          <ul className="room-grid">
            {rooms.map((r) => (
              <li key={r.roomId} className={`room-tile room--${r.status.toLowerCase()}`}>
                <strong>{r.roomNumber}</strong>
                <span>{r.roomTypeName}</span>
                <span>{ROOM_STATUS_LABELS[r.status]}</span>
                {/* Açık temizlik işi varsa durumu; yoksa son temizlik zamanı. */}
                {r.openCleaningTaskId
                  ? <span className="room-tile__meta">Temizlik: {r.openCleaningStatus === 'IN_PROGRESS' ? 'sürüyor' : 'bekliyor'}</span>
                  : r.lastCleanedAt && <span className="room-tile__meta">Son temizlik: {formatDateTime(r.lastCleanedAt)}</span>}
              </li>
            ))}
          </ul>
        </section>
      ))}
    </div>
  )
}
