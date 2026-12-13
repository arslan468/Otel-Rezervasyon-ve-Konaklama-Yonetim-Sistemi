// =============================================================================
// components/LoadingState.tsx — "yükleniyor" göstergesi
// -----------------------------------------------------------------------------
// role="status" + aria-live="polite": ekran okuyucu metni araya girmeden okur.
// Animasyonlu nokta components.css'teki .spinner; hareket azaltma tercihi olan
// kullanıcılarda (prefers-reduced-motion) animasyon global.css'te kapatılır.
// =============================================================================
export function LoadingState({ label = 'Yükleniyor…' }: { label?: string }) {
  return (
    <div className="loading" role="status" aria-live="polite">
      <span className="spinner" aria-hidden="true" />
      <span>{label}</span>
    </div>
  )
}
