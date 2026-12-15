// =============================================================================
// pages/admin/ReportsPage.tsx — yönetici raporları
// -----------------------------------------------------------------------------
// NE YAPAR?
//   - Filtreler: otel (boş = dört otelin toplamı), dönem başlangıcı ve bitişi, grafik yılı.
//     Değerler adres çubuğunda (?hotelId=&from=&to=&year=): rapor linki paylaşılabilir.
//   - Dönem özeti kartları: doluluk, net tahsilat, konaklama geliri, rezervasyon/iptal/gelmedi.
//   - Oda tipine göre tahsilat ve en çok satan ek hizmetler tabloları.
//   - Yıllık aylık grafikler (MonthlyCharts).
// DÖNEM KURALI: Bitiş günü HARİÇ ([başlangıç, bitiş)). Varsayılan: bu ayın 1'i -> gelecek
// ayın 1'i, yani tam bu ay. Ekranda bitiş "dahil değil" diye yazılır ki rakam yanlış okunmasın.
// İKİ GELİR NEDEN FARKLI? Net tahsilat paranın kasaya girdiği güne, konaklama geliri
// check-out gününe yazılır (ön ödeme ve iadeler yüzünden aynı ay için farklı çıkar; V009).
// BAĞLANTILAR: api/reports.ts, components/StatTile, MonthlyCharts.
// =============================================================================
import { useState, type FormEvent } from 'react'
import { useSearchParams } from 'react-router'
import { addDays, formatDate, formatMoney, todayInIstanbul } from '../../api/format'
import { fetchHotels } from '../../api/hotels'
import { fetchMonthlyReport, fetchPeriodReport, type ReportSummary } from '../../api/reports'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { FormField } from '../../components/FormField'
import { LoadingState } from '../../components/LoadingState'
import { StatTile } from '../../components/StatTile'
import { MonthlyCharts } from './MonthlyCharts'

// Bu ayın ilk günü ve gelecek ayın ilk günü (İstanbul takvimine göre).
function currentMonthRange(): { from: string; to: string } {
  const today = todayInIstanbul()
  const from = `${today.slice(0, 8)}01`
  const [y, m] = from.split('-').map(Number) as [number, number]
  const to = m === 12 ? `${y + 1}-01-01` : `${y}-${String(m + 1).padStart(2, '0')}-01`
  return { from, to }
}

// "78.45" -> "%78,45" (Türkçede yüzde işareti başta, ondalık virgül).
const percent = (value: string) => `%${value.replace('.', ',')}`

export function ReportsPage() {
  const [params, setParams] = useSearchParams()
  const defaults = currentMonthRange()
  const applied = {
    hotelId: params.get('hotelId') ?? '',
    from: params.get('from') ?? defaults.from,
    to: params.get('to') ?? defaults.to,
    year: params.get('year') ?? todayInIstanbul().slice(0, 4),
  }
  const [form, setForm] = useState(applied)
  const hotelId = applied.hotelId ? Number(applied.hotelId) : undefined

  const hotels = useApi((signal) => fetchHotels(signal), [])
  const period = useApi((signal) => fetchPeriodReport(hotelId, applied.from, applied.to, signal),
    [applied.hotelId, applied.from, applied.to])
  const monthly = useApi((signal) => fetchMonthlyReport(hotelId, Number(applied.year), signal),
    [applied.hotelId, applied.year])

  function handleSubmit(event: FormEvent) {
    event.preventDefault()
    const next: Record<string, string> = {}
    for (const [k, v] of Object.entries(form)) if (v) next[k] = v
    setParams(next)
  }

  // Otel adını tablolarda göstermek için (hotelId -> ad).
  const hotelName = (id: number) =>
    hotels.state.status === 'success' ? hotels.state.data.find((h) => h.id === id)?.name ?? `#${id}` : `#${id}`

  return (
    <div className="stack">
      <form className="card" onSubmit={handleSubmit}>
        <div className="form-grid">
          <FormField label="Otel" render={(id) => (
            <select id={id} className="field__input" value={form.hotelId} onChange={(e) => setForm({ ...form, hotelId: e.target.value })}>
              <option value="">Tüm oteller</option>
              {hotels.state.status === 'success' && hotels.state.data.map((h) => <option key={h.id} value={h.id}>{h.name}</option>)}
            </select>
          )} />
          <FormField label="Dönem başlangıcı" type="date" value={form.from} onChange={(e) => setForm({ ...form, from: e.target.value })} />
          <FormField label="Dönem bitişi (dahil değil)" type="date" min={form.from ? addDays(form.from, 1) : undefined}
                     value={form.to} onChange={(e) => setForm({ ...form, to: e.target.value })} />
          {/* Backend @Min(2025) @Max(2031): seçenekler aynı aralıkta. */}
          <FormField label="Grafik yılı" render={(id) => (
            <select id={id} className="field__input" value={form.year} onChange={(e) => setForm({ ...form, year: e.target.value })}>
              {[2025, 2026, 2027, 2028, 2029, 2030, 2031].map((y) => <option key={y} value={y}>{y}</option>)}
            </select>
          )} />
        </div>
        <div className="form-actions"><Button type="submit">Raporu getir</Button></div>
      </form>

      <section>
        <h2>Dönem özeti</h2>
        <p className="muted">{formatDate(applied.from)} – {formatDate(addDays(applied.to, -1))} (bitiş dahil son gün)</p>
        {period.state.status === 'loading' && <LoadingState label="Rapor hesaplanıyor…" />}
        {period.state.status === 'error' && <ErrorNotice error={period.state.error} onRetry={period.reload} />}
        {period.state.status === 'success' && (
          <>
            <SummaryTiles summary={period.state.data.summary} />
            <div className="chart-grid">
              <div className="card">
                <h3>Oda tipine göre net tahsilat</h3>
                {period.state.data.roomTypeRevenue.length === 0 ? <EmptyState title="Bu dönemde tahsilat yok" /> : (
                  <table className="data-table">
                    <thead><tr><th scope="col">Otel</th><th scope="col">Oda tipi</th><th scope="col" className="num">Net tahsilat</th></tr></thead>
                    <tbody>
                      {period.state.data.roomTypeRevenue.map((r) => (
                        <tr key={`${r.hotelId}-${r.roomTypeId}`}>
                          <td>{hotelName(r.hotelId)}</td><td>{r.roomTypeName}</td><td className="num">{formatMoney(r.netCollectedAmount)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}
              </div>
              <div className="card">
                <h3>En çok satan ek hizmetler</h3>
                {period.state.data.topServices.length === 0 ? <EmptyState title="Bu dönemde hizmet satışı yok" /> : (
                  <table className="data-table">
                    <thead><tr><th scope="col">Otel</th><th scope="col">Hizmet</th><th scope="col" className="num">Adet</th><th scope="col" className="num">Tutar</th></tr></thead>
                    <tbody>
                      {period.state.data.topServices.map((s) => (
                        <tr key={`${s.hotelId}-${s.serviceCode}`}>
                          <td>{hotelName(s.hotelId)}</td><td>{s.serviceName}</td><td className="num">{s.quantity}</td>
                          <td className="num">{formatMoney(s.totalAmount)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}
              </div>
            </div>
          </>
        )}
      </section>

      <section>
        <h2>{applied.year} yılı aylık görünüm</h2>
        {monthly.state.status === 'loading' && <LoadingState label="Aylık veriler yükleniyor…" />}
        {monthly.state.status === 'error' && <ErrorNotice error={monthly.state.error} onRetry={monthly.reload} />}
        {monthly.state.status === 'success' && <MonthlyCharts months={monthly.state.data} />}
      </section>
    </div>
  )
}

// Özet kartları: doluluk en başta (otelciliğin ana ölçüsü), sonra para, sonra adetler.
function SummaryTiles({ summary: s }: { summary: ReportSummary }) {
  return (
    <div className="stat-grid">
      <StatTile label="Doluluk" value={percent(s.occupancyRatePercent)} detail={`${s.occupiedRoomNights} / ${s.capacityRoomNights} oda-gece`} />
      <StatTile label="Net tahsilat" value={formatMoney(s.netCollectedAmount)} detail="Tahsilat − iade, ödeme gününe göre" />
      <StatTile label="Konaklama geliri" value={formatMoney(s.stayRevenueAmount)} detail="Dönemde check-out olan konaklamalar" />
      <StatTile label="Rezervasyon" value={String(s.reservationCount)} detail={`${s.cancellationCount} iptal (${percent(s.cancellationRatePercent)}) · ${s.noShowCount} gelmedi`} />
    </div>
  )
}
