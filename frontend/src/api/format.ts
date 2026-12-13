// =============================================================================
// api/format.ts — para ve tarih biçimlendirme yardımcıları
// -----------------------------------------------------------------------------
// PARA: Backend para tutarlarını "1250.00" gibi metin gönderir (DECIMAL(12,2)). Burada
// sayıya (float) ÇEVİRMEDEN yalnızca metin işlemiyle "1.250,00 ₺" yazılır; böylece
// kuruş yuvarlama hatası imkânsızdır (sözleşme 11.5: para string).
// TARİH: "2026-12-20" (LocalDate) değerleri saat dilimi içermez. new Date("2026-12-20")
// UTC gece yarısı sayılır ve bazı saat dilimlerinde bir önceki güne kayar; bu yüzden
// yıl/ay/gün parçalanıp yerel tarih olarak kurulur. Otellerin saat dilimi Europe/Istanbul.
// BAĞLANTI: components/Money.tsx, pages/public/AvailabilityPage.tsx, HotelPage.tsx.
// =============================================================================

// "1250.5" / "-30.00" / "1250" -> "1.250,50 ₺". Geçersiz metin olduğu gibi döner.
export function formatMoney(amount: string | null | undefined, currency = '₺'): string {
  if (amount === null || amount === undefined || amount === '') return '—'
  const match = /^(-?)(\d+)(?:\.(\d+))?$/.exec(amount.trim())
  if (!match) return amount
  const [, sign = '', intPart = '0', fraction = ''] = match
  // Tam sayı kısmına sağdan üçerli nokta (Türkçe binlik ayırıcı).
  const grouped = intPart.replace(/\B(?=(\d{3})+(?!\d))/g, '.')
  // Kuruş her zaman iki hane (backend zaten 2 hane gönderir; güvenlik için tamamlanır).
  const cents = (fraction + '00').slice(0, 2)
  return `${sign}${grouped},${cents} ${currency}`
}

// "2026-12-20" -> Date (yerel saatle o günün 00:00'ı).
export function parseIsoDate(iso: string): Date {
  const [y = 1970, m = 1, d = 1] = iso.split('-').map(Number)
  return new Date(y, m - 1, d)
}

// "2026-12-20" -> "20 Aralık 2026, Pazar" gibi okunur metin (Intl, tarayıcı yerleşik).
export function formatDate(iso: string, withWeekday = false): string {
  return parseIsoDate(iso).toLocaleDateString('tr-TR', {
    day: 'numeric', month: 'long', year: 'numeric', ...(withWeekday ? { weekday: 'long' } : {}),
  })
}

// Date -> "YYYY-MM-DD" (yerel tarih parçalarıyla; toISOString UTC'ye çevirip gün kaydırırdı).
export function toIsoDate(date: Date): string {
  const y = date.getFullYear()
  const m = String(date.getMonth() + 1).padStart(2, '0')
  const d = String(date.getDate()).padStart(2, '0')
  return `${y}-${m}-${d}`
}

// Bugünün İstanbul'daki tarihi. Kullanıcının bilgisayarı başka saat diliminde olsa da
// otelin "bugün"ü esas alınır (backend de tarih doğrulamasını İstanbul gününe göre yapar).
export function todayInIstanbul(): string {
  // en-CA biçimi doğrudan "YYYY-MM-DD" üretir.
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Istanbul' }).format(new Date())
}

// "YYYY-MM-DD" + n gün -> "YYYY-MM-DD".
export function addDays(iso: string, days: number): string {
  const date = parseIsoDate(iso)
  date.setDate(date.getDate() + days)
  return toIsoDate(date)
}

// İki tarih arasındaki gece sayısı (giriş 20, çıkış 23 -> 3 gece).
export function nightsBetween(checkIn: string, checkOut: string): number {
  const ms = parseIsoDate(checkOut).getTime() - parseIsoDate(checkIn).getTime()
  // Yaz saati geçişinde gün 23/25 saat olabilir; Math.round bunu düzeltir.
  return Math.round(ms / 86_400_000)
}
