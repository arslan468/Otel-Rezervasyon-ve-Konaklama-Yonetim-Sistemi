// =============================================================================
// pages/reception/CleaningPage.tsx — temizlik işleri (housekeeping)
// -----------------------------------------------------------------------------
// NE YAPAR? GET /reception/cleaning-tasks (isteğe bağlı durum filtresi) ve kat görevlisi
// listesi (GET /reception/housekeepers). İş akışı:
//   PENDING     : check-out trigger'ı açtı (V008). "Başlat" + kat görevlisi seçimi.
//   IN_PROGRESS : "Tamamla" (isteğe bağlı not). Trigger odayı AVAILABLE yapar, last_cleaned_at yazar.
//   DONE        : yalnız bilgi.
// İYİMSER KİLİT: Her istekte satırın okunduğu andaki version (row_version) gönderilir.
// Arada başka resepsiyonist aynı işi güncellediyse UPDATE 0 satır etkiler ve backend
// 409 VERSION_CONFLICT döner; ekran uyarır ve listeyi yeniler (kimse habersiz ezmez).
// BAĞLANTILAR: api/reception.ts, CleaningController/CleaningService.
// =============================================================================
import { useState } from 'react'
import { ApiError } from '../../api/client'
import { formatDateTime } from '../../api/format'
import {
  completeCleaning, fetchCleaningTasks, fetchHousekeepers, startCleaning, type CleaningStatus, type CleaningTask,
} from '../../api/reception'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { useReceptionHotel } from '../../layouts/ReceptionLayout'

const FILTERS: { value: CleaningStatus | ''; label: string }[] = [
  { value: '', label: 'Açık işler' }, { value: 'PENDING', label: 'Bekleyen' },
  { value: 'IN_PROGRESS', label: 'Süren' }, { value: 'DONE', label: 'Biten' },
]
const STATUS_LABELS: Record<CleaningStatus, string> = { PENDING: 'Bekliyor', IN_PROGRESS: 'Sürüyor', DONE: 'Bitti' }

export function CleaningPage() {
  const { queryHotelId, hotelId } = useReceptionHotel()
  const [filter, setFilter] = useState<CleaningStatus | ''>('')
  const { state, reload } = useApi(async (signal) => {
    const [tasks, housekeepers] = await Promise.all([
      fetchCleaningTasks(queryHotelId, filter || undefined, signal), fetchHousekeepers(queryHotelId, signal),
    ])
    // Filtre yokken bitmiş işler gösterilmez (ekran güncel işe odaklansın).
    return { tasks: filter ? tasks : tasks.filter((t) => t.status !== 'DONE'), housekeepers }
  }, [hotelId, filter])

  return (
    <div className="stack">
      <div className="tabs" role="tablist" aria-label="Temizlik durumu">
        {FILTERS.map((f) => (
          <button key={f.value} type="button" role="tab" aria-selected={f.value === filter}
                  className={`tabs__tab${f.value === filter ? ' tabs__tab--active' : ''}`} onClick={() => setFilter(f.value)}>
            {f.label}
          </button>
        ))}
      </div>
      {state.status === 'loading' && <LoadingState label="Temizlik işleri yükleniyor…" />}
      {state.status === 'error' && <ErrorNotice error={state.error} onRetry={reload} />}
      {state.status === 'success' && (state.data.tasks.length === 0
        ? <EmptyState title="Bu listede temizlik işi yok" />
        : state.data.tasks.map((t) => (
          // key'e version eklenir: iş güncellenince satır formu sıfırlanır.
          <TaskCard key={`${t.id}-${t.version}`} task={t} housekeepers={state.data.housekeepers} onChanged={reload} />
        )))}
    </div>
  )
}

function TaskCard({ task, housekeepers, onChanged }: {
  task: CleaningTask; housekeepers: { id: number; fullName: string }[]; onChanged: () => void
}) {
  const [staffId, setStaffId] = useState(task.assignedStaffId ? String(task.assignedStaffId) : '')
  const [notes, setNotes] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)

  async function act(action: () => Promise<unknown>) {
    setBusy(true)
    setError(null)
    try {
      await action()
      onChanged()
    } catch (err) {
      const apiError = err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.')
      setError(apiError)
      setBusy(false)
    }
  }

  return (
    <article className="card cleaning-task">
      <div className="section-header">
        <h3>Oda {task.roomNumber}</h3>
        <span className={`badge cleaning--${task.status.toLowerCase()}`}>{STATUS_LABELS[task.status]}</span>
      </div>
      <p className="muted">
        Açıldı: {formatDateTime(task.createdAt)}
        {task.startedAt && ` · Başladı: ${formatDateTime(task.startedAt)}`}
        {task.completedAt && ` · Bitti: ${formatDateTime(task.completedAt)}`}
        {task.assignedStaffName && ` · Görevli: ${task.assignedStaffName}`}
      </p>
      {task.notes && <p>Not: {task.notes}</p>}

      {task.status === 'PENDING' && (
        <div className="inline-form">
          <label className="visually-hidden" htmlFor={`hk-${task.id}`}>Kat görevlisi</label>
          <select id={`hk-${task.id}`} className="field__input" value={staffId} onChange={(e) => setStaffId(e.target.value)}>
            <option value="">Kat görevlisi seçin</option>
            {housekeepers.map((h) => <option key={h.id} value={h.id}>{h.fullName}</option>)}
          </select>
          <Button loading={busy} disabled={!staffId} onClick={() => act(() => startCleaning(task.id, Number(staffId), task.version))}>
            Başlat
          </Button>
        </div>
      )}
      {task.status === 'IN_PROGRESS' && (
        <div className="inline-form">
          <label className="visually-hidden" htmlFor={`note-${task.id}`}>Not</label>
          <input id={`note-${task.id}`} className="field__input" placeholder="Not (isteğe bağlı)" maxLength={300}
                 value={notes} onChange={(e) => setNotes(e.target.value)} />
          <Button loading={busy} onClick={() => act(() => completeCleaning(task.id, task.version, notes.trim()))}>Tamamla</Button>
        </div>
      )}
      {error && (
        <ErrorNotice error={error}
          message={error.code === 'VERSION_CONFLICT' ? 'Bu iş siz bakarken başka biri tarafından güncellendi. Güncel hali görmek için listeyi yenileyin.' : undefined}
          onRetry={onChanged} />
      )}
    </article>
  )
}
