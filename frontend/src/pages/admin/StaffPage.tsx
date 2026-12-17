// =============================================================================
// pages/admin/StaffPage.tsx — personel yönetimi ve giriş hesabı açma
// -----------------------------------------------------------------------------
// NE YAPAR?
//   - GET /admin/staff?hotelId=&jobTitle= ile personel listesi (otel ve görev filtresi).
//   - Ekle/düzenle (POST/PUT /admin/staff, version ile iyimser kilit).
//   - Sil (DELETE /admin/staff/{id}?version=, iki adımlı onay: components/DeleteButton). Yalnız
//     hiçbir işe karışmamış personel silinir; hesabı veya işlemi varsa 409 IN_USE -> pasifleştirin.
//   - Hesabı olmayan resepsiyon/müdür personeline giriş hesabı açma
//     (POST /admin/staff/{id}/account: e-posta + ilk parola).
// İŞ KURALLARI (StaffService, backend'de):
//   - Rol görevden türetilir: RECEPTION -> RECEPTION, MANAGER -> ADMIN. Ekranda rol seçilmez;
//     böylece biri kat görevlisini yönetici yapamaz (yetki yükseltme önlemi).
//   - Kat görevlisinin (HOUSEKEEPING) hesabı olmaz; temizlik işine atanır ama sisteme girmez.
//   - MANAGER dışındaki görevlerde otel zorunlu (CK_staff_hotel_required).
//   - Yönetici kendi kaydını pasifleştiremez (kendini kilitlemesin).
//   - Personel pasifleşince hesabı da giriş yapamaz (UserAccountRepository: hesap VE personel aktif olmalı).
// İlk parola sohbet/e-postayla değil, yönetici tarafından kişiye elden verilir; uygulama
// parolayı yalnız BCrypt özeti olarak saklar, düz metni hiçbir yerde göstermez.
// =============================================================================
import { useState, type FormEvent } from 'react'
import { createStaff, createStaffAccount, deleteStaff, fetchStaff, updateStaff, type JobTitle, type Staff } from '../../api/admin'
import { ApiError } from '../../api/client'
import { formatDate, todayInIstanbul } from '../../api/format'
import { fetchHotels } from '../../api/hotels'
import { useApi } from '../../api/useApi'
import { Button } from '../../components/Button'
import { DeleteButton } from '../../components/DeleteButton'
import { EmptyState } from '../../components/EmptyState'
import { ErrorNotice } from '../../components/ErrorNotice'
import { FormField } from '../../components/FormField'
import { LoadingState } from '../../components/LoadingState'
import { RecordForm, type FieldDef } from '../../components/RecordForm'
import { bool, str, useRecordEditor } from './useRecordEditor'

const JOB_LABELS: Record<JobTitle, string> = { RECEPTION: 'Resepsiyon', HOUSEKEEPING: 'Kat görevlisi', MANAGER: 'Müdür' }

export function StaffPage() {
  const hotels = useApi((signal) => fetchHotels(signal), [])
  const [hotelFilter, setHotelFilter] = useState('')
  const [jobFilter, setJobFilter] = useState<JobTitle | ''>('')
  const staff = useApi((signal) => fetchStaff(hotelFilter ? Number(hotelFilter) : undefined, jobFilter || undefined, signal),
    [hotelFilter, jobFilter])
  const [accountFor, setAccountFor] = useState<Staff | null>(null)
  // Silme hatası (409 IN_USE, 400 kendi kaydı vb.); tablonun üstünde gösterilir.
  const [deleteError, setDeleteError] = useState<ApiError | null>(null)

  const editor = useRecordEditor<Staff>((s) => ({
    hotelId: s?.hotelId ? String(s.hotelId) : '', firstName: s?.firstName ?? '', lastName: s?.lastName ?? '',
    jobTitle: s?.jobTitle ?? 'RECEPTION', phone: s?.phone ?? '', hireDate: s?.hireDate ?? todayInIstanbul(), isActive: s?.isActive ?? true,
  }), staff.reload)

  const hotelOptions = hotels.state.status === 'success' ? hotels.state.data : []
  const hotelName = (id: number | null) => (id === null ? 'Zincir geneli' : hotelOptions.find((h) => h.id === id)?.name ?? `#${id}`)

  const fields: FieldDef[] = [
    { name: 'firstName', label: 'Ad', maxLength: 80 }, { name: 'lastName', label: 'Soyad', maxLength: 80 },
    { name: 'jobTitle', label: 'Görev', type: 'select',
      options: (Object.keys(JOB_LABELS) as JobTitle[]).map((j) => ({ value: j, label: JOB_LABELS[j] })) },
    { name: 'hotelId', label: 'Otel', type: 'select', hint: 'Müdür için boş bırakılabilir (zincir geneli)',
      options: [{ value: '', label: 'Zincir geneli' }, ...hotelOptions.map((h) => ({ value: String(h.id), label: h.name }))] },
    { name: 'phone', label: 'Telefon', maxLength: 25 }, { name: 'hireDate', label: 'İşe giriş', type: 'date' },
    { name: 'isActive', label: 'Aktif çalışan', type: 'checkbox' },
  ]

  return (
    <div className="stack">
      <div className="inline-form">
        <label className="visually-hidden" htmlFor="staff-hotel">Otel filtresi</label>
        <select id="staff-hotel" className="field__input" value={hotelFilter} onChange={(e) => setHotelFilter(e.target.value)}>
          <option value="">Tüm oteller</option>
          {hotelOptions.map((h) => <option key={h.id} value={h.id}>{h.name}</option>)}
        </select>
        <label className="visually-hidden" htmlFor="staff-job">Görev filtresi</label>
        <select id="staff-job" className="field__input" value={jobFilter} onChange={(e) => setJobFilter(e.target.value as JobTitle | '')}>
          <option value="">Tüm görevler</option>
          {(Object.keys(JOB_LABELS) as JobTitle[]).map((j) => <option key={j} value={j}>{JOB_LABELS[j]}</option>)}
        </select>
        <Button variant="secondary" onClick={() => editor.open(null)}>Yeni personel</Button>
      </div>

      {editor.editing && (
        <RecordForm title={editor.editing.record ? `${editor.editing.record.firstName} ${editor.editing.record.lastName} düzenle` : 'Yeni personel'}
          fields={fields} values={editor.editing.values} onChange={editor.setValues} saving={editor.saving} error={editor.error}
          onCancel={editor.close}
          onSubmit={() => editor.save((rec, v) => {
            const body = { hotelId: str(v, 'hotelId') ? Number(str(v, 'hotelId')) : null, firstName: str(v, 'firstName'),
              lastName: str(v, 'lastName'), jobTitle: str(v, 'jobTitle') as JobTitle, phone: str(v, 'phone') || null,
              hireDate: str(v, 'hireDate'), isActive: bool(v, 'isActive') }
            return rec ? updateStaff(rec.id, { ...body, version: rec.version }) : createStaff(body)
          })} />
      )}

      {accountFor && <AccountForm staff={accountFor} onClose={() => setAccountFor(null)} onCreated={() => { setAccountFor(null); staff.reload() }} />}

      {deleteError && <ErrorNotice error={deleteError} />}
      {staff.state.status === 'loading' && <LoadingState label="Personel yükleniyor…" />}
      {staff.state.status === 'error' && <ErrorNotice error={staff.state.error} onRetry={staff.reload} />}
      {staff.state.status === 'success' && (staff.state.data.length === 0 ? <EmptyState title="Filtreye uyan personel yok" /> : (
        <div className="table-wrap">
          <table className="data-table">
            <thead><tr><th scope="col">Ad Soyad</th><th scope="col">Görev</th><th scope="col">Otel</th><th scope="col">İşe giriş</th>
              <th scope="col">Giriş hesabı</th><th scope="col">Durum</th><th scope="col"><span className="visually-hidden">İşlemler</span></th></tr></thead>
            <tbody>
              {staff.state.data.map((s) => (
                <tr key={s.id}>
                  <td>{s.firstName} {s.lastName}</td><td>{JOB_LABELS[s.jobTitle]}</td><td>{hotelName(s.hotelId)}</td>
                  <td>{formatDate(s.hireDate)}</td>
                  <td>{s.accountEmail ?? <span className="muted">Yok</span>}</td>
                  <td><span className={`badge ${s.isActive ? 'badge--confirmed' : 'badge--cancelled'}`}>{s.isActive ? 'Aktif' : 'Pasif'}</span></td>
                  <td className="actions">
                    <Button variant="ghost" onClick={() => editor.open(s)}>Düzenle</Button>
                    {/* Hesap açma yalnız hesabı olmayan, aktif, kat görevlisi olmayan personelde. */}
                    {!s.userId && s.isActive && s.jobTitle !== 'HOUSEKEEPING' && (
                      <Button variant="ghost" onClick={() => setAccountFor(s)}>Hesap aç</Button>
                    )}
                    <DeleteButton label={`${s.firstName} ${s.lastName}`} onDelete={() => deleteStaff(s.id, s.version)}
                      onError={setDeleteError} onDeleted={() => { setDeleteError(null); staff.reload() }} />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ))}
    </div>
  )
}

// Giriş hesabı formu: e-posta + ilk parola (10–72 yazdırılabilir ASCII, backend ile aynı desen).
function AccountForm({ staff, onClose, onCreated }: { staff: Staff; onClose: () => void; onCreated: () => void }) {
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)
  const passwordOk = /^[\x20-\x7E]{10,72}$/.test(password)

  async function handleSubmit(event: FormEvent) {
    event.preventDefault()
    setSaving(true)
    setError(null)
    try {
      await createStaffAccount(staff.id, email.trim(), password)
      onCreated()
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
      setSaving(false)
    }
  }

  return (
    <form className="card record-form" onSubmit={handleSubmit} noValidate>
      <h3>{staff.firstName} {staff.lastName} için giriş hesabı</h3>
      <p className="muted">Rol görevden belirlenir: {staff.jobTitle === 'MANAGER' ? 'Yönetici (ADMIN)' : 'Resepsiyon (RECEPTION)'}.
        İlk parolayı kişiye elden verin.</p>
      <div className="form-grid">
        <FormField label="E-posta" type="email" autoComplete="off" value={email} onChange={(e) => setEmail(e.target.value)}
                   error={error?.fieldMessage('email')} />
        <FormField label="İlk parola" type="password" autoComplete="new-password" value={password}
                   onChange={(e) => setPassword(e.target.value)} hint="10–72 karakter, Türkçe harf yok"
                   error={error?.fieldMessage('password')} />
      </div>
      {/* 409: EMAIL_TAKEN (e-posta kullanımda) veya ACCOUNT_EXISTS (personelin zaten hesabı var). */}
      {error && error.fieldErrors.length === 0 && <ErrorNotice error={error} />}
      <div className="form-actions">
        <Button type="submit" loading={saving} disabled={!email.trim() || !passwordOk}>Hesabı aç</Button>
        <Button variant="ghost" disabled={saving} onClick={onClose}>Vazgeç</Button>
      </div>
    </form>
  )
}
