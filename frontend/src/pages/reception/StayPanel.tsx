// =============================================================================
// pages/reception/StayPanel.tsx — açık konaklamanın hesabı, ek hizmetler ve check-out
// -----------------------------------------------------------------------------
// NE YAPAR?
//   HESAP : GET /reception/stays/{id}/bill -> fn_stay_bill (V008). Oda + hizmet + ek ücret
//           toplamı, ödenen ve KALAN BAKİYE veritabanında hesaplanır; ekran sadece gösterir.
//   HİZMET: POST /stays/{id}/services (usp_add_stay_service). Birim fiyat o anda satıra
//           kopyalanır (snapshot). İptal: POST /stay-services/{id}/void + gerekçe; satır
//           silinmez, VOID olur ve toplamdan düşer.
//   ÇIKIŞ : POST /stays/{id}/check-out (usp_check_out). Ödeme parçalarının toplamı kalan
//           bakiyeye EŞİT olmalı. Geç çıkış seçilirse prosedür son gece fiyatının 2 katını
//           ek ücret olarak yazar; bu yüzden ekran beklenen tutara bu ücreti ekler.
//           Başarıda trigger odayı CLEANING yapar ve temizlik işi açar.
// İDEMPOTENCY: Aynı parçalarla tekrar denemede aynı anahtar; ikinci tahsilat oluşmaz.
// BAĞLANTILAR: ReceptionReservationPage, components/PaymentPartsEditor, api/reception.ts.
// =============================================================================
import { useRef, useState } from 'react'
import { ApiError } from '../../api/client'
import { formatDateTime, fromCents, newIdempotencyKey, toCents } from '../../api/format'
import { addStayService, checkOut, fetchBill, fetchExtraServices, voidStayService, type Stay } from '../../api/reception'
import { fetchPaymentMethods } from '../../api/reservations'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { ErrorNotice } from '../../components/ErrorNotice'
import { LoadingState } from '../../components/LoadingState'
import { Money } from '../../components/Money'
import { isBalanced, normalizeParts, PaymentPartsEditor, type PaymentPartDraft } from '../../components/PaymentPartsEditor'

interface StayPanelProps {
  stay: Stay
  hotelId: number
  onCheckedOut: () => void
}

export function StayPanel({ stay, hotelId, onCheckedOut }: StayPanelProps) {
  // Hesap, hizmet seçenekleri ve ödeme yöntemleri paralel çekilir.
  const { state, reload } = useApi(async (signal) => {
    const [bill, services, methods] = await Promise.all([
      fetchBill(stay.id, signal), fetchExtraServices(hotelId, signal), fetchPaymentMethods(signal),
    ])
    return { bill, services, methods }
  }, [stay.id])

  const [serviceId, setServiceId] = useState('')
  const [quantity, setQuantity] = useState('1')
  const [late, setLate] = useState(false)
  const [parts, setParts] = useState<PaymentPartDraft[] | null>(null)
  const [busy, setBusy] = useState<string | null>(null)
  const [error, setError] = useState<ApiError | null>(null)
  // İptal edilmek üzere seçilen hizmet satırı ve gerekçesi (satır içinde küçük form açılır).
  const [voiding, setVoiding] = useState<{ id: number; reason: string } | null>(null)
  const lastCheckout = useRef<{ signature: string; key: string } | null>(null)

  if (state.status === 'loading') return <LoadingState label="Hesap yükleniyor…" />
  if (state.status === 'error') return <ErrorNotice error={state.error} onRetry={reload} />
  const { bill, services, methods } = state.data

  // Geç çıkış ücreti = son gece fiyatı x 2 (usp_check_out ile aynı formül; yalnız ön gösterim).
  const lastNight = bill.nights[bill.nights.length - 1]
  const lateFeeCents = late && lastNight ? (toCents(lastNight.unitPrice) ?? 0) * 2 : 0
  const dueCents = (toCents(bill.balanceAmount) ?? 0) + lateFeeCents
  // Ödenecek tutar yoksa parça gönderilmez (backend boş listeyi "[]" olarak iletir).
  const currentParts = dueCents === 0 ? [] : parts ?? [{ methodCode: methods[0]?.code ?? '', amount: fromCents(dueCents) }]

  // Ortak işlem çalıştırıcı.
  async function run(kind: string, action: () => Promise<unknown>, after: () => void) {
    setBusy(kind)
    setError(null)
    try {
      await action()
      after()
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setBusy(null)
    }
  }

  function handleAddService() {
    void run('add', () => addStayService(stay.id, Number(serviceId), Number(quantity)), () => {
      setServiceId('')
      setQuantity('1')
      setParts(null)   // bakiye değişti; ödeme parçaları yeniden hesaplansın
      reload()
    })
  }

  function handleVoid() {
    if (!voiding?.reason.trim()) return
    const { id, reason } = voiding
    void run(`void-${id}`, () => voidStayService(id, reason.trim()), () => { setVoiding(null); setParts(null); reload() })
  }

  function handleCheckout() {
    const normalized = normalizeParts(currentParts)
    const signature = JSON.stringify({ late, normalized })
    if (lastCheckout.current?.signature !== signature) lastCheckout.current = { signature, key: newIdempotencyKey() }
    const key = lastCheckout.current.key
    void run('checkout', () => checkOut(stay.id, late, key, normalized), onCheckedOut)
  }

  const qty = Number(quantity)
  const canAdd = serviceId !== '' && Number.isInteger(qty) && qty >= 1 && qty <= 100

  return (
    <div className="stack">
      {error && <ErrorNotice error={error} />}

      <section className="card">
        <h3>Konaklama hesabı · Oda {stay.roomNumber}</h3>
        <p className="muted">Giriş: {formatDateTime(stay.actualCheckInAt)}</p>
        <dl className="facts">
          <dt>Oda</dt><dd><Money amount={bill.roomAmount} /></dd>
          <dt>Ek hizmetler</dt><dd><Money amount={bill.servicesAmount} /></dd>
          <dt>Ek ücretler</dt><dd><Money amount={bill.adjustmentsAmount} /></dd>
          <dt>Toplam</dt><dd><strong><Money amount={bill.totalAmount} /></strong></dd>
          <dt>Ödenen (net)</dt><dd><Money amount={bill.netPaidAmount} /></dd>
          <dt>Kalan bakiye</dt><dd><strong><Money amount={bill.balanceAmount} /></strong></dd>
        </dl>
      </section>

      <section className="card">
        <h3>Ek hizmetler</h3>
        {bill.services.length === 0 ? <p className="muted">Henüz hizmet eklenmedi.</p> : (
          <div className="table-wrap">
            <table className="data-table">
              <thead><tr><th scope="col">Hizmet</th><th scope="col">Adet</th><th scope="col" className="num">Birim</th>
                <th scope="col" className="num">Tutar</th><th scope="col">Durum</th><th scope="col"><span className="visually-hidden">İşlem</span></th></tr></thead>
              <tbody>
                {bill.services.map((s) => (
                  <tr key={s.id} className={s.status === 'VOID' ? 'row--void' : undefined}>
                    <td>{s.serviceName}</td><td>{s.quantity}</td>
                    <td className="num"><Money amount={s.unitPrice} /></td><td className="num"><Money amount={s.lineTotal} /></td>
                    <td>{s.status === 'VOID' ? 'İptal' : 'Aktif'}</td>
                    <td>{s.status === 'ACTIVE' && (voiding?.id === s.id
                      ? (
                        <span className="inline-form">
                          <input className="field__input" aria-label="İptal gerekçesi" placeholder="Gerekçe" maxLength={300}
                                 value={voiding.reason} onChange={(e) => setVoiding({ id: s.id, reason: e.target.value })} />
                          <Button variant="danger" loading={busy === `void-${s.id}`} disabled={!voiding.reason.trim() || busy !== null}
                                  onClick={handleVoid}>Onayla</Button>
                          <Button variant="ghost" onClick={() => setVoiding(null)}>Vazgeç</Button>
                        </span>
                      )
                      : <Button variant="ghost" disabled={busy !== null} onClick={() => setVoiding({ id: s.id, reason: '' })}>İptal et</Button>
                    )}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <div className="inline-form">
          <label className="visually-hidden" htmlFor="svc">Hizmet</label>
          <select id="svc" className="field__input" value={serviceId} onChange={(e) => setServiceId(e.target.value)}>
            <option value="">Hizmet seçin</option>
            {services.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
          <label className="visually-hidden" htmlFor="qty">Adet</label>
          <input id="qty" className="field__input" type="number" min={1} max={100} value={quantity}
                 onChange={(e) => setQuantity(e.target.value)} />
          <Button loading={busy === 'add'} disabled={!canAdd || busy !== null} onClick={handleAddService}>Ekle</Button>
        </div>
      </section>

      <section className="card">
        <h3>Check-out</h3>
        <label className="checkbox">
          <input type="checkbox" checked={late} onChange={(e) => { setLate(e.target.checked); setParts(null) }} />
          Geç çıkış (son gece fiyatının 2 katı ek ücret; odaya bugün yeni misafir girecekse verilemez)
        </label>
        <p>Tahsil edilecek: <Money amount={fromCents(dueCents)} className="strong" /></p>
        {dueCents > 0 && (
          <PaymentPartsEditor methods={methods} totalCents={dueCents} parts={currentParts} onChange={setParts} disabled={busy !== null} />
        )}
        <div className="form-actions">
          <Button loading={busy === 'checkout'} disabled={busy !== null || (dueCents > 0 && !isBalanced(currentParts, dueCents))}
                  onClick={handleCheckout}>
            Check-out yap
          </Button>
        </div>
      </section>
    </div>
  )
}
