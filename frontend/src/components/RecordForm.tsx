// =============================================================================
// components/RecordForm.tsx — alan listesinden üretilen ekle/düzenle formu
// -----------------------------------------------------------------------------
// NE YAPAR? Yönetici ekranlarında beş ayrı tablo (otel, oda tipi, oda, sezon fiyatı, ek
// hizmet) ve personel için aynı kalıpta form gerekir. Her biri için ayrı JSX yazmak yerine
// alanlar bir dizi olarak tanımlanır (ad, etiket, tür, seçenekler) ve bu bileşen çizer.
// Değerler metin/boolean olarak tutulur; sayfa gönderirken backend tiplerine çevirir.
// HATA GÖSTERİMİ: Backend 400 alan hataları (fieldErrors) ilgili alanın altına yazılır;
// 409 VERSION_CONFLICT ve diğer hatalar formun altında kutu olarak gösterilir.
// KULLANAN: pages/admin/CatalogPage.tsx, StaffPage.tsx.
// =============================================================================
import type { FormEvent } from 'react'
import { ApiError } from '../api/client'
import { Button } from './Button'
import { ErrorNotice } from './ErrorNotice'
import { FormField } from './FormField'

export type FieldValue = string | boolean
export type FormValues = Record<string, FieldValue>

export interface FieldDef {
  name: string
  label: string
  type?: 'text' | 'number' | 'date' | 'email' | 'checkbox' | 'select' | 'textarea' | 'money'
  options?: { value: string; label: string }[]
  maxLength?: number
  hint?: string
  disabled?: boolean
}

interface RecordFormProps {
  title: string
  fields: FieldDef[]
  values: FormValues
  onChange: (values: FormValues) => void
  onSubmit: () => void
  onCancel: () => void
  saving: boolean
  error: ApiError | null
}

export function RecordForm({ title, fields, values, onChange, onSubmit, onCancel, saving, error }: RecordFormProps) {
  const set = (name: string, value: FieldValue) => onChange({ ...values, [name]: value })

  function handleSubmit(event: FormEvent) {
    event.preventDefault()
    onSubmit()
  }

  return (
    <form className="card record-form" onSubmit={handleSubmit} noValidate>
      <h3>{title}</h3>
      <div className="form-grid">
        {fields.map((f) => {
          const fieldError = error?.fieldMessage(f.name)
          const value = values[f.name]
          if (f.type === 'checkbox') {
            return (
              <label key={f.name} className="checkbox">
                <input type="checkbox" checked={value === true} disabled={f.disabled}
                       onChange={(e) => set(f.name, e.target.checked)} />
                {f.label}
              </label>
            )
          }
          if (f.type === 'select' || f.type === 'textarea') {
            return (
              <FormField key={f.name} label={f.label} hint={f.hint} error={fieldError} render={(id, describedBy) => (
                f.type === 'select'
                  ? (
                    <select id={id} className="field__input" aria-describedby={describedBy} disabled={f.disabled}
                            value={String(value ?? '')} onChange={(e) => set(f.name, e.target.value)}>
                      {f.options?.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
                    </select>
                  )
                  : (
                    <textarea id={id} className="field__input field__textarea" aria-describedby={describedBy}
                              maxLength={f.maxLength} value={String(value ?? '')} onChange={(e) => set(f.name, e.target.value)} />
                  )
              )} />
            )
          }
          return (
            <FormField key={f.name} label={f.label} hint={f.hint} error={fieldError} disabled={f.disabled}
                       // "money": telefonda ondalık klavye; metin olarak tutulur ("1250.00").
                       type={f.type === 'money' ? 'text' : f.type ?? 'text'} inputMode={f.type === 'money' ? 'decimal' : undefined}
                       maxLength={f.maxLength} value={String(value ?? '')} onChange={(e) => set(f.name, e.target.value)} />
          )
        })}
      </div>
      {/* Alan dışı hatalar: 409 (başkası değiştirdi / kod zaten var), 404, ağ hatası. */}
      {error && error.fieldErrors.length === 0 && (
        <ErrorNotice error={error} message={error.code === 'VERSION_CONFLICT'
          ? 'Bu kayıt siz düzenlerken başka biri tarafından değiştirildi. Vazgeçip listeyi yenileyin, sonra tekrar düzenleyin.'
          : undefined} />
      )}
      <div className="form-actions">
        <Button type="submit" loading={saving}>Kaydet</Button>
        <Button variant="ghost" disabled={saving} onClick={onCancel}>Vazgeç</Button>
      </div>
    </form>
  )
}
