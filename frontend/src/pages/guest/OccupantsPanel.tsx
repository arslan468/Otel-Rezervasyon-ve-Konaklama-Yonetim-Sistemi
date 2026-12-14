// =============================================================================
// pages/guest/OccupantsPanel.tsx — konaklayacak kişilerin kimlik bilgileri
// -----------------------------------------------------------------------------
// NE YAPAR? Rezervasyondaki kişilerin (en fazla partySize) ad, soyad, belge ve doğum tarihini
// toplar; PUT /reservations/{id}/occupants ile LİSTENİN TAMAMINI gönderir.
// Backend (OccupantService, @Transactional + UPDLOCK):
//   - belge (tür + ülke + numara) ile misafir aranır; varsa o kayıt bağlanır, yoksa
//     guests tablosuna yeni kayıt açılır;
//   - reservation_occupants satırları silinip yeniden yazılır (position 1..n);
//   - yalnız PENDING / CONFIRMED / CHECKED_IN durumunda değiştirilebilir (değilse 409).
// NEDEN GEREKLİ? Otelde kalan herkesin kimlik bildirimi yasal zorunluluktur; resepsiyon
// check-in'de bu listeyi görür.
// BAĞLANTI: ReservationDetailPage; api/reservations.ts replaceOccupants.
// =============================================================================
import { useState, type FormEvent } from 'react'
import { ApiError } from '../../api/client'
import { todayInIstanbul } from '../../api/format'
import { replaceOccupants, type OccupantInput } from '../../api/reservations'
import type { DocumentType, Occupant, ReservationResponse } from '../../api/types'
import { Button } from '../../components/Button'
import { ErrorNotice } from '../../components/ErrorNotice'

interface OccupantsPanelProps {
  reservationId: number
  partySize: number
  occupants: Occupant[]
  editable: boolean
  onSaved: (updated: ReservationResponse) => void
}

const EMPTY: OccupantInput = {
  firstName: '', lastName: '', documentType: 'NATIONAL_ID', documentCountry: 'TR', documentNumber: '', birthDate: '',
}

// Backend'den gelen Occupant -> düzenlenebilir form satırı.
function toInput(o: Occupant): OccupantInput {
  return {
    firstName: o.firstName, lastName: o.lastName, documentType: o.documentType,
    documentCountry: o.documentCountry, documentNumber: o.documentNumber, birthDate: o.birthDate,
  }
}

// Satır eksiksiz mi? (backend @NotBlank / @Pattern / @Past kurallarının kısa ön kontrolü)
function isComplete(o: OccupantInput): boolean {
  return Boolean(o.firstName.trim() && o.lastName.trim() && o.documentNumber.trim() && o.birthDate
    && /^[A-Za-z]{2}$/.test(o.documentCountry))
}

export function OccupantsPanel({ reservationId, partySize, occupants, editable, onSaved }: OccupantsPanelProps) {
  // Kayıtlı liste varsa onunla, yoksa tek boş satırla başlanır.
  const [rows, setRows] = useState<OccupantInput[]>(occupants.length > 0 ? occupants.map(toInput) : [{ ...EMPTY }])
  const [editing, setEditing] = useState(false)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)

  function update(i: number, patch: Partial<OccupantInput>) {
    setRows((prev) => prev.map((r, idx) => (idx === i ? { ...r, ...patch } : r)))
  }

  async function handleSave(event: FormEvent) {
    event.preventDefault()
    setSaving(true)
    setError(null)
    try {
      const updated = await replaceOccupants(reservationId, rows.map((r) => ({
        ...r, firstName: r.firstName.trim(), lastName: r.lastName.trim(),
        documentCountry: r.documentCountry.toUpperCase(), documentNumber: r.documentNumber.trim(),
      })))
      setEditing(false)
      onSaved(updated)
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setSaving(false)
    }
  }

  // Görüntüleme modu: kayıtlı kişilerin listesi.
  if (!editing) {
    return (
      <section className="card">
        <div className="section-header">
          <h2>Konaklayacak kişiler</h2>
          {editable && <Button variant="secondary" onClick={() => setEditing(true)}>Düzenle</Button>}
        </div>
        {occupants.length === 0
          ? <p className="muted">Henüz kişi bilgisi girilmedi. Check-in'i hızlandırmak için şimdi ekleyebilirsiniz.</p>
          : (
            <ol className="occupant-list">
              {occupants.map((o) => (
                // Belge numarasının yalnız son 3 hanesi gösterilir (ekran paylaşımında gizlilik).
                <li key={o.position}>{o.firstName} {o.lastName} <span className="muted">
                  ({o.documentType === 'PASSPORT' ? 'Pasaport' : 'Kimlik'} {o.documentCountry} •••{o.documentNumber.slice(-3)})
                </span></li>
              ))}
            </ol>
          )}
      </section>
    )
  }

  return (
    <section className="card">
      <h2>Konaklayacak kişiler</h2>
      <p className="muted">En fazla {partySize} kişi. Kayıtlı liste, gönderdiğiniz listeyle tamamen değiştirilir.</p>
      <form onSubmit={handleSave} noValidate className="stack">
        {rows.map((row, i) => (
          <fieldset key={i} className="occupant-row">
            <legend>{i + 1}. kişi</legend>
            <div className="form-grid">
              <input className="field__input" aria-label={`${i + 1}. kişi ad`} placeholder="Ad" value={row.firstName}
                     onChange={(e) => update(i, { firstName: e.target.value })} />
              <input className="field__input" aria-label={`${i + 1}. kişi soyad`} placeholder="Soyad" value={row.lastName}
                     onChange={(e) => update(i, { lastName: e.target.value })} />
              <select className="field__input" aria-label={`${i + 1}. kişi belge türü`} value={row.documentType}
                      onChange={(e) => update(i, { documentType: e.target.value as DocumentType })}>
                <option value="NATIONAL_ID">T.C. kimlik</option>
                <option value="PASSPORT">Pasaport</option>
              </select>
              <input className="field__input" aria-label={`${i + 1}. kişi belge ülkesi`} placeholder="Ülke (TR)" maxLength={2}
                     value={row.documentCountry} onChange={(e) => update(i, { documentCountry: e.target.value })} />
              <input className="field__input" aria-label={`${i + 1}. kişi belge numarası`} placeholder="Belge no" maxLength={30}
                     value={row.documentNumber} onChange={(e) => update(i, { documentNumber: e.target.value })} />
              <input className="field__input" type="date" aria-label={`${i + 1}. kişi doğum tarihi`} max={todayInIstanbul()}
                     value={row.birthDate} onChange={(e) => update(i, { birthDate: e.target.value })} />
            </div>
            {rows.length > 1 && (
              <Button variant="ghost" onClick={() => setRows((prev) => prev.filter((_, idx) => idx !== i))}>Kişiyi kaldır</Button>
            )}
          </fieldset>
        ))}
        {/* Backend hatası: aynı belge iki kez (400), durum uygun değil (409), alan hataları. */}
        {error && <ErrorNotice error={error} message={error.fieldErrors.length > 0
          ? error.fieldErrors.map((f) => f.message).join(' ') : undefined} />}
        <div className="form-actions">
          {rows.length < partySize && (
            <Button variant="secondary" onClick={() => setRows((prev) => [...prev, { ...EMPTY }])}>Kişi ekle</Button>
          )}
          <Button type="submit" loading={saving} disabled={!rows.every(isComplete)}>Kaydet</Button>
          <Button variant="ghost" disabled={saving} onClick={() => setEditing(false)}>Vazgeç</Button>
        </div>
      </form>
    </section>
  )
}
