// =============================================================================
// api/useApi.ts — veri çeken ekranlar için ortak React kancası (hook)
// -----------------------------------------------------------------------------
// NE YAPAR? Bir API çağrısını çalıştırır ve sonucunu üç durumdan biriyle verir:
//   loading (yükleniyor) | error (ApiError ile) | success (veri).
// Sözleşme 11.5 her ekranda yükleniyor/hata/boş durumlarının gösterilmesini ister;
// her sayfa bu üç durumu kendi useState'leriyle yazmasın diye tek yerde toplandı.
// NEDEN AbortController? Kullanıcı istek sürerken başka otele geçerse eski istek iptal
// edilir; aksi halde geç gelen eski yanıt yeni otelin bilgisinin üzerine yazabilirdi
// (yarış durumu / race condition).
// KULLANIM: const { state, reload } = useApi((signal) => fetchHotel(id, signal), [id])
// BAĞLANTI: pages/public/*.tsx; client.ts'deki ApiError.
// =============================================================================
import { useCallback, useEffect, useState, type DependencyList } from 'react'
import { ApiError } from './client'

// "Ayrık birleşim" (discriminated union): status alanına bakınca TypeScript hangi
// alanların var olduğunu bilir; ör. status==='success' ise data kesin tanımlıdır.
export type ApiState<T> =
  | { status: 'loading' }
  | { status: 'error'; error: ApiError }
  | { status: 'success'; data: T }

export function useApi<T>(load: (signal: AbortSignal) => Promise<T>, deps: DependencyList) {
  const [state, setState] = useState<ApiState<T>>({ status: 'loading' })
  // reloadKey değişince effect yeniden çalışır: "Tekrar dene" düğmesi bunu artırır.
  const [reloadKey, setReloadKey] = useState(0)

  useEffect(() => {
    const controller = new AbortController()
    setState({ status: 'loading' })
    load(controller.signal)
      .then((data) => setState({ status: 'success', data }))
      .catch((err: unknown) => {
        // İptal edilen istek: bileşen kapandı veya parametre değişti; durum güncellenmez.
        if (controller.signal.aborted) return
        const apiError = err instanceof ApiError
          ? err
          : new ApiError(0, 'UNKNOWN', 'Beklenmeyen bir hata oluştu.')
        setState({ status: 'error', error: apiError })
      })
    // Temizlik fonksiyonu: bileşen ekrandan kalkınca ya da deps değişince istek iptal.
    return () => controller.abort()
    // load her render'da yeni fonksiyon olduğundan bağımlılık listesi çağıran taraftan gelir.
  }, [...deps, reloadKey])

  const reload = useCallback(() => setReloadKey((k) => k + 1), [])
  return { state, reload }
}
