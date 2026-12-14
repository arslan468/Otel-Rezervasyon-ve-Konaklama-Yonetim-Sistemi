// =============================================================================
// components/Countdown.tsx — ödeme süresi geri sayımı (PENDING rezervasyon)
// -----------------------------------------------------------------------------
// NE YAPAR? usp_create_reservation_hold rezervasyonu 30 dakikalığına tutar (hold_expires_at,
// V005). Bu bileşen kalan süreyi "12:34" biçiminde saniye saniye gösterir; süre bitince
// onExpire'ı bir kez çağırır (sayfa rezervasyonu yeniden çeker, durum EXPIRED görünür).
// SAAT FARKI: Kullanıcının bilgisayar saati yanlış olabilir. Backend yanıtta kendi saatini
// (serverTime) de gönderir; aradaki fark (offset) bir kez hesaplanır ve geri sayım sunucu
// saatine göre yapılır. Böylece saati 5 dk ileri olan bilgisayarda da süre doğru görünür.
// Asıl karar yine sunucuda: süresi geçmiş ödeme usp_pay_reservation'da THROW 51002 olur
// ve ReservationExpiryJob dakikada bir süresi dolanları EXPIRED yapar.
// =============================================================================
import { useEffect, useRef, useState } from 'react'

interface CountdownProps {
  expiresAt: string        // holdExpiresAt (UTC Instant)
  serverTime: string       // yanıtın üretildiği sunucu zamanı
  onExpire?: () => void
}

// Milisaniyeyi "dd:ss" metnine çevirir.
function format(ms: number): string {
  const total = Math.max(0, Math.ceil(ms / 1000))
  const minutes = Math.floor(total / 60)
  const seconds = total % 60
  return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`
}

export function Countdown({ expiresAt, serverTime, onExpire }: CountdownProps) {
  // Sunucu saati - tarayıcı saati: yalnız bileşen ilk çizildiğinde ölçülür (useRef sabit tutar).
  const offset = useRef(Date.parse(serverTime) - Date.now())
  const remaining = () => Date.parse(expiresAt) - (Date.now() + offset.current)
  const [left, setLeft] = useState(remaining)
  // onExpire'ın en güncel halini tut; effect her render'da yeniden kurulmasın.
  const expireRef = useRef(onExpire)
  expireRef.current = onExpire

  useEffect(() => {
    // Saniyede bir kalan süreyi güncelle; 0'a inince dur ve bildir.
    const timer = window.setInterval(() => {
      const value = remaining()
      setLeft(value)
      if (value <= 0) {
        window.clearInterval(timer)
        expireRef.current?.()
      }
    }, 1000)
    return () => window.clearInterval(timer)
    // expiresAt değişirse (yeni rezervasyon) zamanlayıcı yeniden kurulur.
  }, [expiresAt])

  // Son 5 dakikada uyarı rengi (components.css .countdown--urgent).
  const urgent = left < 5 * 60 * 1000
  return (
    // role="timer": ekran okuyucuya bunun bir sayaç olduğunu söyler; aria-live="off" her
    // saniye okumasın diye.
    <span className={`countdown${urgent ? ' countdown--urgent' : ''}`} role="timer" aria-live="off">
      {left > 0 ? format(left) : 'Süre doldu'}
    </span>
  )
}
