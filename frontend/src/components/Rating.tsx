// =============================================================================
// components/Rating.tsx — otel puanı gösterimi
// -----------------------------------------------------------------------------
// averageRating, reviews tablosundaki puanların ortalamasıdır ve backend'den metin
// ("4.6") gelir; hiç yorum yoksa null. Ana sayfa kartları ve otel ayrıntısı kullanır.
// =============================================================================
export function Rating({ average, count }: { average: string | null; count: number }) {
  if (!average || count === 0) return <p className="rating rating--none">Henüz değerlendirme yok</p>
  return (
    <p className="rating">
      {/* "4.6" -> "4,6": Türkçede ondalık ayırıcı virgüldür. */}
      <strong>{average.replace('.', ',')}</strong> / 5 <span className="rating__count">({count} değerlendirme)</span>
    </p>
  )
}
