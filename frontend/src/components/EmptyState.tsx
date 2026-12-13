// =============================================================================
// components/EmptyState.tsx — "kayıt yok" durumu
// -----------------------------------------------------------------------------
// İstek başarılı ama liste boşsa (ör. seçilen tarihlerde boş oda yok) kullanıcıya boş
// bir alan yerine açıklama ve isteğe bağlı bir sonraki adım (action) gösterilir.
// Sözleşme 11.5'in "empty" durumu şartını karşılar.
// =============================================================================
import type { ReactNode } from 'react'

export function EmptyState({ title, message, action }: { title: string; message?: string; action?: ReactNode }) {
  return (
    <div className="empty">
      <p className="empty__title">{title}</p>
      {message && <p className="empty__text">{message}</p>}
      {action}
    </div>
  )
}
