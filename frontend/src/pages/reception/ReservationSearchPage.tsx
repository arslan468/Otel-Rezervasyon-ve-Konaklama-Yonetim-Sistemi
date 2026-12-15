// =============================================================================
// pages/reception/ReservationSearchPage.tsx — otelin rezervasyonlarında arama
// -----------------------------------------------------------------------------
// NE YAPAR? GET /reception/reservations ile filtreli, sayfalı liste:
//   code     : rezervasyon kodunun bir parçası (backend LIKE '%..%', joker karakterler kaçışlı)
//   status   : tek durum (ör. CONFIRMED = check-in bekleyenler)
//   fromDate / toDate : giriş tarihi aralığı
// Filtreler adres çubuğunda tutulur (yenile/geri düğmesi aynı aramaya döner).
// Sonuçlar yalnız resepsiyonistin otelinden gelir (backend otel kapsamı); başka otelin
// rezervasyonu hiçbir filtreyle görünmez.
// BAĞLANTILAR: api/reception.ts searchReservations, ReceptionReservationPage, Pagination.
// =============================================================================
import { useState, type FormEvent } from 'react'
import { Link, useSearchParams } from 'react-router'
import { formatDate } from '../../api/format'
import { searchReservations } from '../../api/reception'
import type { ReservationStatus } from '../../api/types'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { FormField } from '../../components/FormField'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { Pagination } from '../../components/Pagination'
import { StatusBadge } from '../../components/StatusBadge'
import { useReceptionHotel } from '../../layouts/ReceptionLayout'

const PAGE_SIZE = 20
// Durum filtresi seçenekleri (reservations.status CHECK değerleri).
const STATUSES: { value: ReservationStatus | ''; label: string }[] = [
  { value: '', label: 'Tümü' }, { value: 'PENDING', label: 'Ödeme bekliyor' }, { value: 'CONFIRMED', label: 'Onaylandı' },
  { value: 'CHECKED_IN', label: 'Konaklıyor' }, { value: 'COMPLETED', label: 'Tamamlandı' },
  { value: 'CANCELLED', label: 'İptal' }, { value: 'EXPIRED', label: 'Süresi doldu' }, { value: 'NO_SHOW', label: 'Gelmedi' },
]

export function ReservationSearchPage() {
  const { queryHotelId, hotelId } = useReceptionHotel()
  const [params, setParams] = useSearchParams()
  // Uygulanan filtreler adresten okunur; form ise kullanıcı yazarken ayrı durumda tutulur.
  const applied = {
    code: params.get('code') ?? '',
    status: (params.get('status') ?? '') as ReservationStatus | '',
    fromDate: params.get('fromDate') ?? '',
    toDate: params.get('toDate') ?? '',
  }
  const page = Math.max(0, Number(params.get('page') ?? 0) || 0)
  const [form, setForm] = useState(applied)

  const { state, reload } = useApi(
    (signal) => searchReservations({ hotelId: queryHotelId, ...applied, page, size: PAGE_SIZE }, signal),
    [hotelId, params.toString()],
  )

  function handleSubmit(event: FormEvent) {
    event.preventDefault()
    // Boş filtreler adrese yazılmaz; yeni aramada ilk sayfaya dönülür.
    const next: Record<string, string> = {}
    for (const [k, v] of Object.entries(form)) if (v) next[k] = v.trim()
    setParams(next)
  }

  return (
    <div className="stack">
      <form className="card" onSubmit={handleSubmit}>
        <div className="form-grid">
          <FormField label="Rezervasyon kodu" placeholder="ör. AH261214" value={form.code}
                     onChange={(e) => setForm({ ...form, code: e.target.value })} />
          <FormField label="Durum" render={(id) => (
            <select id={id} className="field__input" value={form.status}
                    onChange={(e) => setForm({ ...form, status: e.target.value as ReservationStatus | '' })}>
              {STATUSES.map((s) => <option key={s.value} value={s.value}>{s.label}</option>)}
            </select>
          )} />
          <FormField label="Giriş tarihi (başlangıç)" type="date" value={form.fromDate}
                     onChange={(e) => setForm({ ...form, fromDate: e.target.value })} />
          <FormField label="Giriş tarihi (bitiş)" type="date" value={form.toDate}
                     onChange={(e) => setForm({ ...form, toDate: e.target.value })} />
        </div>
        <div className="form-actions"><Button type="submit">Ara</Button></div>
      </form>

      {state.status === 'loading' && <LoadingState />}
      {state.status === 'error' && <ErrorNotice error={state.error} onRetry={reload} />}
      {state.status === 'success' && (state.data.items.length === 0
        ? <EmptyState title="Filtreye uyan rezervasyon yok" />
        : (
          <>
            <div className="table-wrap">
              <table className="data-table">
                <thead>
                  <tr><th scope="col">Kod</th><th scope="col">Oda tipi</th><th scope="col">Tarihler</th>
                    <th scope="col">Kişi</th><th scope="col">Durum</th><th scope="col" className="num">Tutar</th></tr>
                </thead>
                <tbody>
                  {state.data.items.map((r) => (
                    <tr key={r.id}>
                      <td><Link to={`/reception/reservations/${r.id}`}>{r.reservationCode}</Link></td>
                      <td>{r.roomTypeName}</td>
                      <td>{formatDate(r.checkInDate)} – {formatDate(r.checkOutDate)}</td>
                      <td>{r.partySize}</td>
                      <td><StatusBadge status={r.status} /></td>
                      <td className="num"><Money amount={r.roomAmount} /></td>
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
