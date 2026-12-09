/*
================================================================================
  03_catalog_seed.sql — KATALOG ÖRNEK VERİSİNİN DOĞRULANMASI
================================================================================
  NE TEST EDİLİR? (seed/001_catalog.sql yüklendikten sonra)
    1) 4 otel var ve kodları IST, ANK, SIV, CNK.
    2) Her otelde tam 20 oda: 10 Standart, 6 Deluxe, 4 Suit (PDF: en az 20 oda).
    3) Oda tipi kapasiteleri 2 / 3 / 4.
    4) Aynı otelde aynı oda numarası iki kez yok (4. gündeki trigger'ın kuralı; veri şimdiden uyuyor).
    5) Aynı oda tipinde çakışan sezon aralığı yok (4. gündeki trigger'ın kuralı).
       İki aralık [a1,b1) ve [a2,b2) çakışır  <=>  a1 < b2 VE a2 < b1.
    6) Her otelde 4 ek hizmet ve en az 2 resepsiyon + 3 kat görevlisi var; 1 genel yönetici var.
    7) Sezon fiyatı her zaman temel fiyattan yüksek (sezon = zamlı dönem).

  Başarısızlıkta THROW -> migrate.py "KALDI" -> CI kırmızı.
================================================================================
*/
SET NOCOUNT ON;

-- 1) Oteller
IF (SELECT COUNT(*) FROM dbo.hotels WHERE code IN ('IST', 'ANK', 'SIV', 'CNK')) <> 4
    THROW 50000, N'4 otel (IST, ANK, SIV, CNK) bulunamadı', 1;

-- 2) Otel başına oda dağılımı. Oda -> oda tipi -> otel zinciriyle gruplanır
--    (rooms tablosunda hotel_id yok, 3NF gereği tip üzerinden bulunur).
IF EXISTS (
    SELECT h.code
    FROM dbo.hotels h
    JOIN dbo.room_types rt ON rt.hotel_id = h.id
    JOIN dbo.rooms r ON r.room_type_id = rt.id
    WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK')
    GROUP BY h.code
    HAVING COUNT(*) <> 20
        OR SUM(CASE WHEN rt.code = 'STANDARD' THEN 1 ELSE 0 END) <> 10
        OR SUM(CASE WHEN rt.code = 'DELUXE' THEN 1 ELSE 0 END) <> 6
        OR SUM(CASE WHEN rt.code = 'SUITE' THEN 1 ELSE 0 END) <> 4)
    THROW 50000, N'Bir otelde oda dağılımı 10/6/4 değil', 1;

-- 3) Kapasiteler
IF EXISTS (SELECT 1 FROM dbo.room_types
           WHERE (code = 'STANDARD' AND capacity <> 2) OR (code = 'DELUXE' AND capacity <> 3) OR (code = 'SUITE' AND capacity <> 4))
    THROW 50000, N'Oda tipi kapasiteleri 2/3/4 değil', 1;

-- 4) Otel içinde oda numarası benzersizliği
IF EXISTS (
    SELECT rt.hotel_id, r.room_number
    FROM dbo.rooms r JOIN dbo.room_types rt ON rt.id = r.room_type_id
    GROUP BY rt.hotel_id, r.room_number
    HAVING COUNT(*) > 1)
    THROW 50000, N'Aynı otelde tekrarlanan oda numarası var', 1;

-- 5) Aynı oda tipinde çakışan aktif sezon (self-join: tablo kendisiyle karşılaştırılır;
--    a.id < b.id her çifti bir kez kontrol eder).
IF EXISTS (
    SELECT 1
    FROM dbo.season_prices a
    JOIN dbo.season_prices b
      ON b.room_type_id = a.room_type_id AND a.id < b.id
     AND a.is_active = 1 AND b.is_active = 1
     AND a.start_date < b.end_date AND b.start_date < a.end_date)
    THROW 50000, N'Aynı oda tipinde çakışan sezon aralığı var', 1;

-- 6) Hizmet ve personel
IF EXISTS (SELECT h.id FROM dbo.hotels h LEFT JOIN dbo.extra_services e ON e.hotel_id = h.id
           WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK') GROUP BY h.id HAVING COUNT(e.id) <> 4)
    THROW 50000, N'Her otelde 4 ek hizmet olmalı', 1;

IF EXISTS (SELECT h.id FROM dbo.hotels h LEFT JOIN dbo.staff s ON s.hotel_id = h.id
           WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK') GROUP BY h.id
           HAVING SUM(CASE WHEN s.job_title = 'RECEPTION' THEN 1 ELSE 0 END) < 2
               OR SUM(CASE WHEN s.job_title = 'HOUSEKEEPING' THEN 1 ELSE 0 END) < 3)
    THROW 50000, N'Her otelde en az 2 resepsiyon ve 3 kat görevlisi olmalı', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.staff WHERE job_title = 'MANAGER' AND hotel_id IS NULL)
    THROW 50000, N'Genel yönetici (otelsiz MANAGER) yok', 1;

-- 7) Sezon fiyatı > temel fiyat
IF EXISTS (SELECT 1 FROM dbo.season_prices sp JOIN dbo.room_types rt ON rt.id = sp.room_type_id
           WHERE sp.nightly_price <= rt.base_price)
    THROW 50000, N'Sezon fiyatı temel fiyattan yüksek olmalı', 1;

DECLARE @room_count int = (SELECT COUNT(*) FROM dbo.rooms);
DECLARE @season_total int = (SELECT COUNT(*) FROM dbo.season_prices);
PRINT N'03_catalog_seed: ' + CAST(@room_count AS nvarchar(10)) + N' oda, ' +
      CAST(@season_total AS nvarchar(10)) + N' sezon fiyatı; dağılım, kapasite ve çakışma kontrolleri tamam';
GO
