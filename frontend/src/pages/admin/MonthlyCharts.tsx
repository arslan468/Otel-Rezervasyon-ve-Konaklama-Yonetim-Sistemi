// =============================================================================
// pages/admin/MonthlyCharts.tsx — aylık doluluk ve tahsilat grafikleri (Recharts)
// -----------------------------------------------------------------------------
// NE YAPAR? GET /admin/reports/monthly yanıtındaki 12 ayı iki AYRI grafikle çizer:
//   1) Doluluk oranı (%)  : çizgi grafik (zaman içinde değişim)
//   2) Net tahsilat (₺)   : çubuk grafik (ay ay büyüklük)
// NEDEN İKİ GRAFİK, TEK GRAFİKTE İKİ EKSEN DEĞİL? Yüzde (0–100) ile TL (yüz binler) farklı
// ölçekler; çift y-eksenli grafik iki çizginin kesiştiği yeri anlamlıymış gibi gösterir ve
// yanıltır. Her ölçü kendi ekseninde okunur.
// RENK: Her grafik tek seridir, renk kimlik taşımaz; marka bakır rengi (tokens.css
// --color-copper, krem kart üzerinde 3:1 üstü kontrast) kullanılır, gösterge (legend) gerekmez.
// SAYI DÖNÜŞÜMÜ: Recharts eksen çizmek için number ister; tutar metni yalnız ÇİZİM için
// Number'a çevrilir. Üzerine gelince açılan kutu (tooltip) ve tablo, backend'in orijinal
// metnini formatMoney ile gösterir; ekrandaki rakamda yuvarlama olmaz.
// ERİŞİLEBİLİRLİK: Grafiğin altında aynı verinin tablosu var (<details>), renk görmeyen veya
// ekran okuyucu kullanan yönetici değerleri oradan okur.
// =============================================================================
import {
  Bar, BarChart, CartesianGrid, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from 'recharts'
import { formatMoney } from '../../api/format'
import type { MonthlyReport } from '../../api/reports'

const MONTHS = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara']
const SERIES_COLOR = '#a5552a'    // tokens.css --color-copper
const GRID_COLOR = '#e2d8c6'      // tokens.css --color-line (sönük ızgara)
const AXIS_COLOR = '#5d6573'      // tokens.css --color-muted

// Grafik satırı: çizim için sayı + gösterim için orijinal metin.
interface Row {
  label: string
  occupancy: number
  occupancyText: string
  collected: number
  collectedText: string
}

// Eksen etiketi: 125000 -> "125 B" (binlik kısaltma), okunur kalsın.
function compactTl(value: number): string {
  if (Math.abs(value) >= 1_000_000) return `${(value / 1_000_000).toLocaleString('tr-TR', { maximumFractionDigits: 1 })} Mn`
  if (Math.abs(value) >= 1_000) return `${Math.round(value / 1_000).toLocaleString('tr-TR')} B`
  return value.toLocaleString('tr-TR')
}

// Ortak tooltip: ay adı + değerin tam metni (yuvarlanmamış).
// Recharts'ın verdiği alanlardan yalnız ikisi kullanılır: fare grafikte mi (active) ve o ayın satırı.
interface TooltipProps {
  active?: boolean
  payload?: readonly { payload?: unknown }[]
  kind: 'occupancy' | 'collected'
}

function ChartTooltip({ active, payload, kind }: TooltipProps) {
  const row = payload?.[0]?.payload as Row | undefined
  if (!active || !row) return null
  return (
    <div className="chart-tooltip">
      <strong>{row.label}</strong>
      <span>{kind === 'occupancy' ? `Doluluk: %${row.occupancyText.replace('.', ',')}` : `Net tahsilat: ${formatMoney(row.collectedText)}`}</span>
    </div>
  )
}

export function MonthlyCharts({ months }: { months: MonthlyReport[] }) {
  // Ay sırası backend'den 1..12 gelir; yine de sıralanır (grafik ekseni karışmasın).
  const rows: Row[] = [...months].sort((a, b) => a.month - b.month).map((m) => ({
    label: MONTHS[m.month - 1] ?? String(m.month),
    occupancy: Number(m.summary.occupancyRatePercent),
    occupancyText: m.summary.occupancyRatePercent,
    collected: Number(m.summary.netCollectedAmount),
    collectedText: m.summary.netCollectedAmount,
  }))

  return (
    <div className="chart-grid">
      <figure className="card chart-card">
        <figcaption><h3>Aylık doluluk oranı (%)</h3></figcaption>
        {/* ResponsiveContainer: grafik kartın genişliğine uyar (mobilde daralır). */}
        <ResponsiveContainer width="100%" height={260}>
          <LineChart data={rows} margin={{ top: 8, right: 16, bottom: 0, left: 0 }}>
            <CartesianGrid stroke={GRID_COLOR} vertical={false} />
            <XAxis dataKey="label" stroke={AXIS_COLOR} tickLine={false} />
            {/* Doluluk her zaman 0–100 arası: eksen sabit, aylar arası karşılaştırma dürüst kalır. */}
            <YAxis domain={[0, 100]} stroke={AXIS_COLOR} tickLine={false} width={48} unit="%" />
            <Tooltip content={(p) => <ChartTooltip active={p.active} payload={p.payload} kind="occupancy" />} />
            <Line type="monotone" dataKey="occupancy" stroke={SERIES_COLOR} strokeWidth={2}
                  dot={{ r: 4, strokeWidth: 2, fill: '#fffdf8' }} activeDot={{ r: 6 }} isAnimationActive={false} />
          </LineChart>
        </ResponsiveContainer>
      </figure>

      <figure className="card chart-card">
        <figcaption><h3>Aylık net tahsilat (₺)</h3></figcaption>
        <ResponsiveContainer width="100%" height={260}>
          <BarChart data={rows} barCategoryGap="30%" margin={{ top: 8, right: 16, bottom: 0, left: 0 }}>
            <CartesianGrid stroke={GRID_COLOR} vertical={false} />
            <XAxis dataKey="label" stroke={AXIS_COLOR} tickLine={false} />
            <YAxis stroke={AXIS_COLOR} tickLine={false} width={56} tickFormatter={compactTl} />
            <Tooltip cursor={{ fill: 'rgb(27 42 65 / 6%)' }} content={(p) => <ChartTooltip active={p.active} payload={p.payload} kind="collected" />} />
            {/* Üstü 4 px yuvarlatılmış ince çubuklar; çubuklar arası boşluk BarChart barCategoryGap ile. */}
            <Bar dataKey="collected" fill={SERIES_COLOR} radius={[4, 4, 0, 0]} isAnimationActive={false} />
          </BarChart>
        </ResponsiveContainer>
      </figure>

      {/* Tablo görünümü: grafiklerin verisi metin olarak (erişilebilirlik ve kesin değer için). */}
      <details className="chart-table">
        <summary>Aylık değerleri tablo olarak göster</summary>
        <div className="table-wrap">
          <table className="data-table">
            <thead>
              <tr><th scope="col">Ay</th><th scope="col" className="num">Doluluk</th><th scope="col" className="num">Dolu oda-gece</th>
                <th scope="col" className="num">Net tahsilat</th><th scope="col" className="num">Konaklama geliri</th>
                <th scope="col" className="num">Rezervasyon</th><th scope="col" className="num">İptal</th></tr>
            </thead>
            <tbody>
              {[...months].sort((a, b) => a.month - b.month).map((m) => (
                <tr key={m.month}>
                  <td>{MONTHS[m.month - 1]}</td>
                  <td className="num">%{m.summary.occupancyRatePercent.replace('.', ',')}</td>
                  <td className="num">{m.summary.occupiedRoomNights} / {m.summary.capacityRoomNights}</td>
                  <td className="num">{formatMoney(m.summary.netCollectedAmount)}</td>
                  <td className="num">{formatMoney(m.summary.stayRevenueAmount)}</td>
                  <td className="num">{m.summary.reservationCount}</td>
                  <td className="num">{m.summary.cancellationCount}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </details>
    </div>
  )
}
