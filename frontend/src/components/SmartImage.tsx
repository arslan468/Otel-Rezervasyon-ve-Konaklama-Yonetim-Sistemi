// =============================================================================
// components/SmartImage.tsx — yüklenirken parlayan, yüklenince yumuşakça beliren fotoğraf
// -----------------------------------------------------------------------------
// NE YAPAR? Bir <img>'yi bir kap (<span class="smart-img">) içine koyar:
//   - Fotoğraf inerken kap "shimmer" (soldan sağa kayan ışık) animasyonu gösterir.
//   - onLoad gelince .smart-img--loaded sınıfı eklenir; CSS fotoğrafı opaklık 0 -> 1 ve
//     hafif büyükten normale geçişle gösterir (styles/components.css "SmartImage" bölümü).
//   - onError gelirse (CDN'e ulaşılamadı) fotoğraf gizlenir, kap marka renklerinde degrade
//     olarak kalır. Böylece internet olmadan da sayfa düzeni bozulmaz.
// NEDEN ayrı bileşen? Aynı davranış ana sayfa, otel ayrıntısı, müsaitlik ve giriş
// ekranlarında kullanılıyor; her sayfada tekrar yazılmasın.
// BAĞLANTI: media/images.ts (fotoğraf künyesi ve CDN adresi), pages/public/*.
// =============================================================================
import { useState } from 'react'
import { photoSrcSet, photoUrl, type PhotoCredit } from '../media/images'

interface SmartImageProps {
  // Katalogdaki fotoğraf (media/images.ts). Yoksa yalnız degrade yer tutucu çizilir.
  photo?: PhotoCredit
  // API'den gelen hazır adres (HotelSummary.coverImageUrl) varsa katalog fotoğrafından önce gelir.
  src?: string | null
  alt?: string
  className?: string
  // sizes: sayfada fotoğrafın kaplayacağı genişlik; srcSet'ten doğru boyutun seçilmesi için.
  sizes?: string
  // eager: ilk ekranda görünen büyük fotoğraf (hero) hemen insin, lazy beklemesin.
  eager?: boolean
}

export function SmartImage({ photo, src, alt, className, sizes = '100vw', eager = false }: SmartImageProps) {
  // 'loading' -> 'loaded' veya 'failed'. Durum sınıf adına yansır, görünümü CSS yönetir.
  const [status, setStatus] = useState<'loading' | 'loaded' | 'failed'>('loading')
  const url = src ?? (photo ? photoUrl(photo) : undefined)
  const classes = ['smart-img', `smart-img--${url ? status : 'failed'}`, className].filter(Boolean).join(' ')

  return (
    <span className={classes}>
      {url && status !== 'failed' && (
        <img
          src={url}
          // srcSet yalnız katalog fotoğrafında: API adresinin farklı boyutları olmayabilir.
          srcSet={!src && photo ? photoSrcSet(photo) : undefined}
          sizes={sizes}
          alt={alt ?? photo?.alt ?? ''}
          loading={eager ? 'eager' : 'lazy'}
          // decoding="async": büyük fotoğrafın çözülmesi sayfa çizimini bekletmez.
          decoding="async"
          onLoad={() => setStatus('loaded')}
          onError={() => setStatus('failed')}
        />
      )}
    </span>
  )
}
