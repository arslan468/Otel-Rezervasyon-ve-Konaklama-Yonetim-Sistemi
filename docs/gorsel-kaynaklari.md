# Görsel ve yazı tipi kaynakları

Sitedeki fotoğraflar **temsilidir**: gerçek otel binası değil, otelin bulunduğu şehirden bir manzara
veya örnek bir otel odasıdır. Katalog kodda tek yerde tutulur: `frontend/src/media/images.ts`.

## Lisans

- **Fotoğraflar:** [Unsplash License](https://unsplash.com/license). Ticari kullanım dahil ücretsiz,
  izin istemeden kullanılabilir; atıf zorunlu değildir ama aşağıda fotoğrafçılar belirtilmiştir.
  Yalnız ücretsiz fotoğraflar seçildi (Unsplash+ değil). Fotoğraflar Unsplash'ın kendi CDN'inden
  (`images.unsplash.com`) gösterilir; Unsplash da fotoğrafların bu şekilde (hotlink) kullanılmasını
  önerir. CDN ekrana göre boyut (`w=`) ve biçim (`auto=format`, WebP/AVIF) üretir.
- **Yazı tipleri:** Inter ve Playfair Display, [SIL Open Font License 1.1](https://openfontlicense.org).
  `@fontsource-variable/*` npm paketleriyle derlemeye gömülür; dış sunucuya istek gitmez.

## Fotoğraflar

| Kullanım | Fotoğrafçı (Unsplash) | Kaynak |
|---|---|---|
| Ana sayfa hero: İstanbul Boğazı, vapur | @yapici | https://unsplash.com/photos/ferry-crossing-bosphorus-in-istanbul-WA1u0scVLZU |
| Anadolu İstanbul: Süleymaniye siluet | @ibuzn | https://unsplash.com/photos/suleymaniye-mosque-skyline-in-istanbul-2uemAqyp9rk |
| Anadolu Ankara: Ankara Kalesi | @cengizozarpat | https://unsplash.com/photos/a-castle-with-a-flag-on-top-of-it-ozW-I1FsDxc |
| Anadolu Sivas: tarihi Selçuklu yapısı | @birleylii | https://unsplash.com/photos/a-large-brick-building-with-towers-xDu5SZt2M14 |
| Anadolu Çankırı: katmanlı tepeler | @ahmetyuksek | https://unsplash.com/photos/arid-layered-hills-at-golden-hour-qmWlY90JkiM |
| Standart Oda | @visualsofdana | https://unsplash.com/photos/hotel-bedroom-with-wooden-bed-T5pL6ciEn-I |
| Deluxe Oda | @vojtechbruzek | https://unsplash.com/photos/white-bed-linen-with-throw-pillows-Yrxr3bsPdS0 |
| Suit | @akaunas | https://unsplash.com/photos/white-bed-linen-with-brown-wooden-bed-frame-67-sOi7mVIk |
| Giriş/kayıt arka planı: otel lobisi | @framesforyourheart | https://unsplash.com/photos/modern-hotel-lobby-with-designer-furniture-and-wood-walls-zSG-kd-L6vw |
| Ana sayfa "Neden biz": havuz | @bugaiova_valeriya | https://unsplash.com/photos/a-large-swimming-pool-surrounded-by-palm-trees-_pPHgeHz1uk |

## Eşleme kuralı

- Otel fotoğrafı `hotels.code` (IST, ANK, SIV, CNK) ile, kod bilinmiyorsa şehir adıyla seçilir.
  API `coverImageUrl` gönderirse o önceliklidir.
- Oda fotoğrafı oda tipi koduna (STANDARD/DELUXE/SUITE) veya adına göre seçilir; müsaitlik
  yanıtında kod olmadığı için ad da eşlenir. Bilinmeyen yeni tip standart oda fotoğrafını alır.
- CDN'e ulaşılamazsa `SmartImage` bileşeni marka renklerinde degrade gösterir; düzen bozulmaz.
