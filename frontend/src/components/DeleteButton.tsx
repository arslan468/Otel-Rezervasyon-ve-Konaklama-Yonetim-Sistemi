// =============================================================================
// components/DeleteButton.tsx — iki adımlı (onaylı) silme düğmesi
// -----------------------------------------------------------------------------
// NE YAPAR? İlk tıklamada silmez, "Emin misiniz? Evet, sil / Vazgeç" seçeneklerini gösterir.
// "Evet, sil" ile verilen onDelete() çağrılır (api/admin.ts deleteRoomType vb. -> DELETE
// /api/v1/admin/...). Başarılıysa onDeleted() (liste yeniden çekilir), hata olursa onError().
// NEDEN window.confirm DEĞİL? Tarayıcı açılır penceresi sayfayı kilitler, stillenemez ve
// otomatik testlerde (Playwright) ayrıca ele alınması gerekir; satır içi onay daha sadedir.
// NEDEN hata dışarı veriliyor? Tablo hücresi dar; 409 IN_USE ("kullanıldığı için silinemez,
// pasifleştirin") mesajı bölümün üstünde ErrorNotice ile gösterilir (CatalogPage).
// BAĞLANTILAR: pages/admin/CatalogPage.tsx (oda tipi, sezon, oda, ek hizmet satırları),
// backend AdminCatalogController @DeleteMapping uçları.
// =============================================================================
import { useState } from 'react'
import { ApiError } from '../api/client'
import { Button } from './Button'

interface DeleteButtonProps {
  // Ekran okuyucu ve onay metni için kaydın adı (ör. "Oda 101").
  label: string
  onDelete: () => Promise<unknown>
  onDeleted: () => void
  onError: (err: ApiError) => void
}

export function DeleteButton({ label, onDelete, onDeleted, onError }: DeleteButtonProps) {
  // confirming: ilk tıklamadan sonra onay düğmeleri görünür; busy: istek sürerken çift tıklamayı önler.
  const [confirming, setConfirming] = useState(false)
  const [busy, setBusy] = useState(false)

  async function run() {
    setBusy(true)
    try {
      await onDelete()
      onDeleted()
    } catch (err) {
      // ApiError dışındaki beklenmeyen hatalar da aynı biçime sokulur ki ErrorNotice gösterebilsin.
      onError(err instanceof ApiError ? err : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.'))
    } finally {
      setBusy(false)
      setConfirming(false)
    }
  }

  if (!confirming) {
    return <Button variant="ghost" aria-label={`${label} sil`} onClick={() => setConfirming(true)}>Sil</Button>
  }
  return (
    <span className="inline-form" role="group" aria-label={`${label} silinsin mi?`}>
      <Button variant="danger" loading={busy} onClick={run}>Evet, sil</Button>
      <Button variant="ghost" disabled={busy} onClick={() => setConfirming(false)}>Vazgeç</Button>
    </span>
  )
}
