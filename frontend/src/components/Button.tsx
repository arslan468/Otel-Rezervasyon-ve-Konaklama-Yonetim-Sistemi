// =============================================================================
// components/Button.tsx — uygulamanın ortak düğmesi
// -----------------------------------------------------------------------------
// NE YAPAR? <button>'ı üç görünümle (primary/secondary/ghost) ve "yükleniyor" durumuyla sarar.
// NEDEN loading? Ödeme, giriş gibi isteklerde kullanıcı iki kez tıklarsa iki istek gider.
// loading=true iken düğme devre dışıdır; çift gönderim önlenir (backend'deki idempotency
// anahtarı ikinci savunma hattıdır).
// Stil: styles/components.css içindeki .btn sınıfları.
// =============================================================================
import type { ButtonHTMLAttributes } from 'react'

type Variant = 'primary' | 'secondary' | 'ghost' | 'danger'

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: Variant
  loading?: boolean
}

export function Button({ variant = 'primary', loading = false, disabled, className, children, type, ...rest }: ButtonProps) {
  return (
    <button
      // Varsayılan "button": form içinde yanlışlıkla gönderim yapılmasın; gönderim düğmeleri type="submit" verir.
      type={type ?? 'button'}
      className={['btn', `btn--${variant}`, className].filter(Boolean).join(' ')}
      disabled={disabled || loading}
      // aria-busy: ekran okuyucuya işlemin sürdüğünü bildirir (erişilebilirlik).
      aria-busy={loading || undefined}
      {...rest}
    >
      {loading ? 'Lütfen bekleyin…' : children}
    </button>
  )
}
