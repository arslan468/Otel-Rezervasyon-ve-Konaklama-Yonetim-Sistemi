// =============================================================================
// components/FormField.tsx — etiketli form alanı + hata mesajı
// -----------------------------------------------------------------------------
// NE YAPAR? <label>, <input> (veya verilen alt eleman) ve altında hata metnini tek kalıpta
// çizer. Backend 400 VALIDATION_ERROR döndüğünde ApiError.fieldMessage("email") ile
// alınan Türkçe mesaj (ör. "geçerli bir e-posta olmalı") ilgili alanın altına yazılır.
// ERİŞİLEBİLİRLİK: htmlFor/id eşleşmesi etikete tıklayınca alana odaklanır;
// aria-invalid ve aria-describedby ekran okuyucuya hatayı okutur.
// BAĞLANTI: LoginPage, RegisterPage, AvailabilityPage formları.
// =============================================================================
import { useId, type InputHTMLAttributes, type ReactNode } from 'react'

// children Omit edilir: input'un children'ı ReactNode'dur, biz alanı "render" ile özelleştiriyoruz.
interface FormFieldProps extends Omit<InputHTMLAttributes<HTMLInputElement>, 'children'> {
  label: string
  error?: string
  hint?: string
  // input yerine <select> gibi özel eleman vermek için; verilen eleman id'yi ve describedBy'ı kendisi bağlar.
  render?: (id: string, describedBy: string | undefined) => ReactNode
}

export function FormField({ label, error, hint, render, id, ...inputProps }: FormFieldProps) {
  // useId: aynı formda iki "E-posta" alanı olsa bile benzersiz kimlik üretir.
  const generatedId = useId()
  const fieldId = id ?? generatedId
  const messageId = `${fieldId}-message`
  const describedBy = error || hint ? messageId : undefined

  return (
    <div className={`field${error ? ' field--error' : ''}`}>
      <label className="field__label" htmlFor={fieldId}>{label}</label>
      {render
        ? render(fieldId, describedBy)
        : <input id={fieldId} className="field__input" aria-invalid={Boolean(error)} aria-describedby={describedBy} {...inputProps} />}
      {(error || hint) && (
        <p id={messageId} className={error ? 'field__error' : 'field__hint'}>{error ?? hint}</p>
      )}
    </div>
  )
}
