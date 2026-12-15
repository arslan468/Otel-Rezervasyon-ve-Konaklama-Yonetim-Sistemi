// =============================================================================
// pages/admin/useRecordEditor.ts — "ekle / düzenle" durumunu yöneten ortak kanca
// -----------------------------------------------------------------------------
// Yönetici tablolarının hepsinde aynı döngü var:
//   1) "Yeni" veya satırdaki "Düzenle" -> form açılır (değerler kayıttan doldurulur)
//   2) Kaydet -> POST (yeni) veya PUT (mevcut, version ile)
//   3) Başarı -> form kapanır, liste yeniden çekilir; hata -> form açık kalır, hata gösterilir
// Bu kanca 1–3'ü tek yerde tutar; sayfa yalnız "kayıt -> form değerleri" ve
// "form değerleri -> istek" dönüşümlerini yazar.
// TİP: T kayıt tipi (ör. AdminRoomType). editing.record null ise yeni kayıt formudur.
// =============================================================================
import { useState } from 'react'
import { ApiError } from '../../api/client'
import type { FormValues } from '../../components/RecordForm'

export function useRecordEditor<T>(toValues: (record: T | null) => FormValues, onSaved: () => void) {
  const [editing, setEditing] = useState<{ record: T | null; values: FormValues } | null>(null)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState<ApiError | null>(null)

  // Formu aç: record verilirse düzenleme, null ise yeni kayıt.
  function open(record: T | null) {
    setError(null)
    setEditing({ record, values: toValues(record) })
  }

  function close() {
    setEditing(null)
    setError(null)
  }

  function setValues(values: FormValues) {
    setEditing((prev) => (prev ? { ...prev, values } : prev))
  }

  // save: sayfanın verdiği istek fonksiyonu (POST veya PUT) çalıştırılır.
  async function save(request: (record: T | null, values: FormValues) => Promise<unknown>) {
    if (!editing) return
    setSaving(true)
    setError(null)
    try {
      await request(editing.record, editing.values)
      setEditing(null)
      onSaved()
    } catch (err) {
      setError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setSaving(false)
    }
  }

  return { editing, open, close, setValues, save, saving, error }
}

// Form değerinden metin/boolean/sayı okuma yardımcıları (FormValues string | boolean tutar).
export const str = (v: FormValues, k: string) => String(v[k] ?? '').trim()
export const bool = (v: FormValues, k: string) => v[k] === true
export const num = (v: FormValues, k: string) => Number(str(v, k))
