// =============================================================================
// pages/admin/AuditLogPage.tsx — işlem geçmişi (audit_log)
// -----------------------------------------------------------------------------
// NE YAPAR? GET /admin/audit-logs ile kimin, ne zaman, hangi kayıtta, neyi değiştirdiğini
// sayfalı listeler. Filtreler: tablo adı, kayıt numarası, tarih aralığı (İstanbul günü).
// NEREDEN GELİYOR? audit_log tablosuna YALNIZ trigger'lar yazar (V004: tr_reservations_audit ve
// tr_payments_audit; yani rezervasyon ve ödeme tablolarındaki her ekleme/güncelleme). İşlemi
// yapan kullanıcı ve kaynak (API / JOB / SEED / DATABASE) SESSION_CONTEXT'ten okunur
// (ProcedureExecutor her bağlantıda ayarlar). Uygulamanın bu tabloya yazma veya silme
// yolu yoktur; bu yüzden kayıt sonradan "düzeltilemez" (denetim izi güvenilir).
// oldValues / newValues JSON metindir (FOR JSON); satır açılınca biçimli gösterilir.
// =============================================================================
import { useState, type FormEvent } from 'react'
import { useSearchParams } from 'react-router'
import { fetchAuditLogs, type AuditLog } from '../../api/admin'
import { formatDateTime } from '../../api/format'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { FormField } from '../../components/FormField'
import { LoadingState } from '../../components/LoadingState'
import { Pagination } from '../../components/Pagination'

const PAGE_SIZE = 50
const ACTION_LABELS: Record<AuditLog['action'], string> = { INSERT: 'Ekleme', UPDATE: 'Güncelleme', DELETE: 'Silme' }
// Kaynak kodu -> açıklama (SESSION_CONTEXT 'source').
const SOURCE_LABELS: Record<string, string> = { API: 'Uygulama', JOB: 'Zamanlanmış iş', SEED: 'Demo veri', DATABASE: 'Doğrudan SQL' }

// JSON metnini okunur girintili hale getir; bozuksa olduğu gibi göster.
function pretty(json: string | null): string {
  if (!json) return '—'
  try { return JSON.stringify(JSON.parse(json), null, 2) } catch { return json }
}

export function AuditLogPage() {
  const [params, setParams] = useSearchParams()
  const applied = {
    tableName: params.get('tableName') ?? '', recordId: params.get('recordId') ?? '',
    fromDate: params.get('fromDate') ?? '', toDate: params.get('toDate') ?? '',
  }
  const page = Math.max(0, Number(params.get('page') ?? 0) || 0)
  const [form, setForm] = useState(applied)

  const { state, reload } = useApi((signal) => fetchAuditLogs({
    tableName: applied.tableName || undefined, recordId: applied.recordId ? Number(applied.recordId) : undefined,
    fromDate: applied.fromDate || undefined, toDate: applied.toDate || undefined, page, size: PAGE_SIZE,
  }, signal), [params.toString()])

  function handleSubmit(event: FormEvent) {
    event.preventDefault()
    const next: Record<string, string> = {}
    for (const [k, v] of Object.entries(form)) if (v.trim()) next[k] = v.trim()
    setParams(next)
  }

  return (
    <div className="stack">
      <form className="card" onSubmit={handleSubmit}>
        <div className="form-grid">
          {/* Backend tablo adını [a-z_] ile sınırlar (SQL'e güvenli parametre). */}
          <FormField label="Tablo" placeholder="reservations veya payments" value={form.tableName}
                     onChange={(e) => setForm({ ...form, tableName: e.target.value.toLowerCase() })} />
          <FormField label="Kayıt no" type="number" min={1} value={form.recordId}
                     onChange={(e) => setForm({ ...form, recordId: e.target.value })} />
          <FormField label="Başlangıç günü" type="date" value={form.fromDate} onChange={(e) => setForm({ ...form, fromDate: e.target.value })} />
          <FormField label="Bitiş günü" type="date" value={form.toDate} onChange={(e) => setForm({ ...form, toDate: e.target.value })} />
        </div>
        <div className="form-actions"><Button type="submit">Filtrele</Button></div>
      </form>

      {state.status === 'loading' && <LoadingState label="İşlem geçmişi yükleniyor…" />}
      {state.status === 'error' && <ErrorNotice error={state.error} onRetry={reload} />}
      {state.status === 'success' && (state.data.items.length === 0 ? <EmptyState title="Filtreye uyan kayıt yok" /> : (
        <>
          <div className="table-wrap">
            <table className="data-table">
              <thead><tr><th scope="col">Zaman</th><th scope="col">Tablo / kayıt</th><th scope="col">İşlem</th>
                <th scope="col">Yapan</th><th scope="col">Kaynak</th><th scope="col">Değişiklik</th></tr></thead>
              <tbody>
                {state.data.items.map((log) => (
                  <tr key={log.id}>
                    <td>{formatDateTime(log.occurredAt)}</td>
                    <td>{log.tableName} #{log.recordId}</td>
                    <td>{ACTION_LABELS[log.action] ?? log.action}</td>
                    <td>{log.actorEmail ?? <span className="muted">Sistem</span>}</td>
                    <td>{SOURCE_LABELS[log.source] ?? log.source}</td>
                    <td>
                      <details>
                        <summary>Göster</summary>
                        <div className="audit-diff">
                          <div><strong>Önce</strong><pre>{pretty(log.oldValues)}</pre></div>
                          <div><strong>Sonra</strong><pre>{pretty(log.newValues)}</pre></div>
                        </div>
                      </details>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <Pagination page={page} size={PAGE_SIZE} total={state.data.totalElements}
                      onChange={(p) => { const next = new URLSearchParams(params); next.set('page', String(p)); setParams(next) }} />
        </>
      ))}
    </div>
  )
}
