// =============================================================================
// components/Money.tsx — para tutarını Türkçe biçimde gösterir
// -----------------------------------------------------------------------------
// Backend'den gelen metin tutarı ("1250.00") hesaplama yapmadan "1.250,00 ₺" yazar
// (api/format.ts formatMoney). Sayı (float) dönüşümü yapılmadığı için kuruş kaybı olmaz.
// <data value> etiketi makine okunur ham değeri de saklar (test ve erişilebilirlik için).
// =============================================================================
import { formatMoney } from '../api/format'

export function Money({ amount, className }: { amount: string | null | undefined; className?: string }) {
  return <data className={['money', className].filter(Boolean).join(' ')} value={amount ?? ''}>{formatMoney(amount)}</data>
}
