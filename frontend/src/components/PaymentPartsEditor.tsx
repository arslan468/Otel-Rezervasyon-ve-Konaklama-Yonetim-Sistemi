// =============================================================================
// components/PaymentPartsEditor.tsx — bölünmüş (çok parçalı) demo ödeme girişi
// -----------------------------------------------------------------------------
// NE YAPAR? Kullanıcının toplam tutarı en fazla 5 parçaya (ör. 1.000 ₺ kart + 450 ₺ nakit)
// bölmesini sağlar. Her parça: ödeme yöntemi (payment_methods tablosu) + tutar.
// Alt satırda "kalan" gösterilir; kalan 0 değilse onaylanamaz (isBalanced).
// NEDEN 5? Backend PaymentRequest/CheckoutRequest'te @Size(max = 5).
// TUTARLAR: Metin olarak tutulur; toplam kuruş tam sayısıyla hesaplanır (format.ts toCents),
// backend'e "1250.00" biçiminde gider. Toplamın oda bedeline/bakiyeye eşitliğini asıl
// veritabanı denetler (usp_pay_reservation 51004, usp_check_out).
// KULLANAN: misafir ödeme paneli (PaymentPanel), resepsiyon check-out ekranı.
// =============================================================================
import type { PaymentMethod } from '../api/types'
import { formatMoney, fromCents, toCents } from '../api/format'
import { Button } from './Button'

export interface PaymentPartDraft {
  methodCode: string
  amount: string
}

const MAX_PARTS = 5

// Parçalar toplamı hedefe eşit ve her tutar geçerli/pozitif mi?
export function isBalanced(parts: PaymentPartDraft[], totalCents: number): boolean {
  let sum = 0
  for (const p of parts) {
    const c = toCents(p.amount)
    if (c === null || c <= 0 || !p.methodCode) return false
    sum += c
  }
  return sum === totalCents
}

// Backend'e gidecek biçim: tutar "1250.5" yazılmışsa "1250.50"ye normalize edilir.
export function normalizeParts(parts: PaymentPartDraft[]): PaymentPartDraft[] {
  return parts.map((p) => ({ methodCode: p.methodCode, amount: fromCents(toCents(p.amount) ?? 0) }))
}

interface EditorProps {
  methods: PaymentMethod[]
  totalCents: number
  parts: PaymentPartDraft[]
  onChange: (parts: PaymentPartDraft[]) => void
  disabled?: boolean
}

export function PaymentPartsEditor({ methods, totalCents, parts, onChange, disabled }: EditorProps) {
  // Girilmiş geçerli tutarların toplamı; geçersiz satırlar 0 sayılır.
  const entered = parts.reduce((sum, p) => sum + (toCents(p.amount) ?? 0), 0)
  const remaining = totalCents - entered

  // i. satırın bir alanını değiştir (dizi kopyalanır; React durumu doğrudan değiştirilmez).
  function updatePart(i: number, patch: Partial<PaymentPartDraft>) {
    onChange(parts.map((p, idx) => (idx === i ? { ...p, ...patch } : p)))
  }

  // Yeni satır: kalan tutar varsa onunla dolu gelir (kullanıcı tekrar hesaplamasın).
  function addPart() {
    onChange([...parts, { methodCode: methods[0]?.code ?? '', amount: remaining > 0 ? fromCents(remaining) : '' }])
  }

  return (
    <div className="payment-parts">
      {parts.map((part, i) => (
        <div className="payment-parts__row" key={i}>
          <label className="visually-hidden" htmlFor={`pm-${i}`}>{i + 1}. parça ödeme yöntemi</label>
          <select id={`pm-${i}`} className="field__input" value={part.methodCode} disabled={disabled}
                  onChange={(e) => updatePart(i, { methodCode: e.target.value })}>
            {methods.map((m) => <option key={m.code} value={m.code}>{m.name}</option>)}
          </select>
          <label className="visually-hidden" htmlFor={`pa-${i}`}>{i + 1}. parça tutarı</label>
          {/* inputMode="decimal": telefonda rakam klavyesi açılır. */}
          <input id={`pa-${i}`} className="field__input" inputMode="decimal" placeholder="0.00" value={part.amount}
                 disabled={disabled} onChange={(e) => updatePart(i, { amount: e.target.value })} />
          {parts.length > 1 && (
            <Button variant="ghost" disabled={disabled} onClick={() => onChange(parts.filter((_, idx) => idx !== i))}
                    aria-label={`${i + 1}. parçayı kaldır`}>Kaldır</Button>
          )}
        </div>
      ))}
      <div className="payment-parts__footer">
        {parts.length < MAX_PARTS && remaining > 0 && (
          <Button variant="secondary" disabled={disabled} onClick={addPart}>Parça ekle</Button>
        )}
        {/* Kalan 0 ise yeşil, değilse uyarı rengi; metin de durumu söyler. */}
        <span className={remaining === 0 ? 'ok-text' : 'warn-text'}>
          {remaining === 0 ? 'Tutar tamam' : remaining > 0
            ? `Kalan: ${formatMoney(fromCents(remaining))}`
            : `Fazla: ${formatMoney(fromCents(-remaining))}`}
        </span>
      </div>
    </div>
  )
}
