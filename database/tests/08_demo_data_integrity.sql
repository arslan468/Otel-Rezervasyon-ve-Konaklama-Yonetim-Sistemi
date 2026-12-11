/*
================================================================================
  08_demo_data_integrity.sql — DEMO VERİSİNİN BÜTÜNLÜK KONTROLÜ
================================================================================
  NE TEST EDİLİR?
    seed/002_demo_data.sql'in ürettiği verinin iş kurallarıyla TUTARLI olduğu:
      1) 800 demo rezervasyon, 200 demo misafir; 7 durumun hepsi var.
      2) Kilit tutan durumlarda (PENDING, CONFIRMED, CHECKED_IN, COMPLETED) kilit sayısı = gece
         sayısı; kapanan durumlarda (CANCELLED, EXPIRED, NO_SHOW) hiç kilit yok.
      3) Her rezervasyonun gece fiyatı satırı sayısı = gece sayısı.
      4) Ödenmiş her rezervasyonda oda tahsilatı = gece fiyatları toplamı; PENDING/EXPIRED'da ödeme yok.
      5) İade, tahsilatın %50'sini aşmıyor; iade yalnızca CANCELLED rezervasyonda.
      6) COMPLETED'ın kapalı, CHECKED_IN'in açık konaklaması var; açık konaklamanın odası OCCUPIED;
         bir odada en fazla bir açık konaklama.
      7) (7. gün) Her check-out'un tamamlanmış (DONE) temizlik işi var; açık konaklaması olmayan
         demo odası AVAILABLE (V007/V008 trigger'ları oda durumunu doğru yönetmiş).
      8) Demo değişiklikleri audit_logs'a SEED kaynağıyla yazılmış.
    Demo verisi yoksa (seed çalışmamışsa) test atlanır.
  NEDEN? Demo verisi doğrudan INSERT/UPDATE ile kuruldu; trigger'lar çoğu kuralı korusa da
  "kilit sayısı = gece sayısı" gibi tablolar arası tutarlılığı burada toplu olarak doğrularız.
  Sunumda raporlar bu veriden üretilecek; verinin kendisi yanlışsa rapor da yanlış olur.
  BAĞLANTI: seed/002_demo_data.sql, scripts/migrate.py (seed sonra test), CI.
================================================================================
*/
SET NOCOUNT ON;

IF NOT EXISTS (SELECT 1 FROM dbo.reservations WHERE reservation_code LIKE 'DEMO-%')
BEGIN
    PRINT N'08_demo_data_integrity: demo verisi yok, atlandı';
    RETURN;
END

-- Demo rezervasyonları ve gece sayıları (her kontrolde tekrar yazmamak için).
DECLARE @demo TABLE (id int PRIMARY KEY, status varchar(20), room_id int, nights int);
INSERT INTO @demo
SELECT id, status, room_id, DATEDIFF(day, check_in_date, check_out_date)
FROM dbo.reservations WHERE reservation_code LIKE 'DEMO-%';

DECLARE @errors nvarchar(max) = N'', @n int;

-- 1) Sayılar ve durum çeşitliliği
IF (SELECT COUNT(*) FROM @demo) <> 800 SET @errors += N'800 rezervasyon bekleniyordu; ';
IF (SELECT COUNT(*) FROM dbo.guests WHERE email LIKE N'misafir%@ornek.local') <> 200 SET @errors += N'200 misafir bekleniyordu; ';
IF (SELECT COUNT(DISTINCT status) FROM @demo) <> 7
BEGIN
    -- Hangi durumların geldiğini de yaz ki eksik olan hemen görülsün.
    DECLARE @seen nvarchar(400) = N'';
    SELECT @seen = CONCAT(@seen, status, N' ') FROM (SELECT DISTINCT status FROM @demo) AS x;
    SET @errors += CONCAT(N'7 durumun hepsi olmalı (gelen: ', @seen, N'); ');
END

-- 2) Kilitler
SELECT @n = COUNT(*) FROM @demo AS d
WHERE d.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
  AND d.nights <> (SELECT COUNT(*) FROM dbo.room_night_locks l WHERE l.reservation_id = d.id AND l.room_id = d.room_id);
IF @n > 0 SET @errors += CONCAT(@n, N' aktif rezervasyonda kilit sayısı yanlış; ');

SELECT @n = COUNT(*) FROM @demo AS d
WHERE d.status IN ('CANCELLED', 'EXPIRED', 'NO_SHOW')
  AND EXISTS (SELECT 1 FROM dbo.room_night_locks l WHERE l.reservation_id = d.id);
IF @n > 0 SET @errors += CONCAT(@n, N' kapalı rezervasyonda kilit kalmış; ');

-- 3) Gece fiyatları
SELECT @n = COUNT(*) FROM @demo AS d
WHERE d.nights <> (SELECT COUNT(*) FROM dbo.reservation_nights rn WHERE rn.reservation_id = d.id);
IF @n > 0 SET @errors += CONCAT(@n, N' rezervasyonda gece fiyatı eksik; ');

-- 4) Oda ödemesi = gece fiyatları toplamı (ödenmiş olanlarda), ödenmemişlerde ödeme yok
SELECT @n = COUNT(*) FROM @demo AS d
WHERE d.status IN ('CONFIRMED', 'CHECKED_IN', 'COMPLETED', 'NO_SHOW')
  AND ISNULL((SELECT SUM(p.amount) FROM dbo.payments p
              JOIN dbo.payment_operations o ON o.id = p.operation_id
              WHERE o.reservation_id = d.id AND o.operation_type = 'ROOM_PAYMENT' AND p.entry_type = 'CHARGE'), -1)
      <> (SELECT SUM(unit_price) FROM dbo.reservation_nights rn WHERE rn.reservation_id = d.id);
IF @n > 0 SET @errors += CONCAT(@n, N' rezervasyonda oda tahsilatı gece toplamına eşit değil; ');

SELECT @n = COUNT(*) FROM @demo AS d
WHERE d.status IN ('PENDING', 'EXPIRED')
  AND EXISTS (SELECT 1 FROM dbo.payment_operations o WHERE o.reservation_id = d.id);
IF @n > 0 SET @errors += CONCAT(@n, N' ödenmemiş rezervasyonda ödeme var; ');

-- 5) İadeler
SELECT @n = COUNT(*) FROM dbo.payments AS r
JOIN dbo.payments AS o ON o.id = r.original_payment_id
JOIN dbo.payment_operations AS po ON po.id = r.operation_id
JOIN @demo AS d ON d.id = po.reservation_id
WHERE r.entry_type = 'REFUND' AND (r.amount > ROUND(o.amount * 0.50, 2) OR d.status <> 'CANCELLED');
IF @n > 0 SET @errors += CONCAT(@n, N' iade kuralı ihlali; ');

-- 6) Konaklamalar ve oda durumu
SELECT @n = COUNT(*) FROM @demo AS d
WHERE d.status = 'COMPLETED'
  AND NOT EXISTS (SELECT 1 FROM dbo.stays s WHERE s.reservation_id = d.id AND s.actual_check_out_at IS NOT NULL);
IF @n > 0 SET @errors += CONCAT(@n, N' tamamlanmış rezervasyonda kapalı konaklama yok; ');

SELECT @n = COUNT(*) FROM @demo AS d
WHERE d.status = 'CHECKED_IN'
  AND NOT EXISTS (SELECT 1 FROM dbo.stays s JOIN dbo.rooms rm ON rm.id = d.room_id
                  WHERE s.reservation_id = d.id AND s.actual_check_out_at IS NULL AND rm.status = 'OCCUPIED');
IF @n > 0 SET @errors += CONCAT(@n, N' otelde olan rezervasyonda açık konaklama/OCCUPIED oda yok; ');

SELECT @n = COUNT(*) FROM (
    SELECT r.room_id
    FROM dbo.stays s JOIN dbo.reservations r ON r.id = s.reservation_id
    WHERE s.actual_check_out_at IS NULL
    GROUP BY r.room_id HAVING COUNT(*) > 1) AS x;
IF @n > 0 SET @errors += CONCAT(@n, N' odada birden fazla açık konaklama; ');

-- 7) Temizlik ve oda durumu (V007 tr_stays_room_status + V008 tr_cleaning_tasks_room_status).
--    Seed her check-out'tan sonra temizliği DONE yapar; trigger iş açtıysa created_at = çıkış zamanı.
SELECT @n = COUNT(*) FROM @demo AS d
JOIN dbo.stays AS s ON s.reservation_id = d.id
WHERE d.status = 'COMPLETED'
  AND NOT EXISTS (SELECT 1 FROM dbo.cleaning_tasks ct
                  WHERE ct.room_id = d.room_id AND ct.status = 'DONE' AND ct.created_at = s.actual_check_out_at);
IF @n > 0 SET @errors += CONCAT(@n, N' check-out için tamamlanmış temizlik işi yok; ');

-- Açık konaklaması olmayan demo odaları AVAILABLE olmalı (OCCUPIED/CLEANING kalmamalı).
SELECT @n = COUNT(*)
FROM dbo.rooms AS rm
WHERE rm.id IN (SELECT room_id FROM @demo)
  AND rm.status <> 'AVAILABLE'
  AND NOT EXISTS (SELECT 1 FROM dbo.stays s JOIN dbo.reservations r ON r.id = s.reservation_id
                  WHERE r.room_id = rm.id AND s.actual_check_out_at IS NULL);
IF @n > 0 SET @errors += CONCAT(@n, N' boş odanın durumu AVAILABLE değil; ');

-- 8) Audit izi
IF NOT EXISTS (SELECT 1 FROM dbo.audit_logs WHERE table_name = 'reservations' AND source = 'SEED')
    SET @errors += N'SEED kaynaklı rezervasyon logu yok; ';
IF NOT EXISTS (SELECT 1 FROM dbo.audit_logs WHERE table_name = 'payments' AND source = 'SEED')
    SET @errors += N'SEED kaynaklı ödeme logu yok; ';

IF @errors <> N''
BEGIN
    DECLARE @m nvarchar(2048) = LEFT(N'Demo veri bütünlüğü bozuk: ' + @errors, 2048);
    THROW 50000, @m, 1;
END

-- Özet: durum dağılımı (sunumda "veri nasıl dağılıyor?" sorusu için).
-- (STRING_AGG yerine CONCAT ile biriktirme: CI'daki SQL Server'da STRING_AGG ayırıcısı Msg 8116 vermişti.)
DECLARE @summary nvarchar(400) = N'';
SELECT @summary = CONCAT(@summary, status, N'=', cnt, N' ')
FROM (SELECT status, COUNT(*) AS cnt FROM @demo GROUP BY status) AS x;
PRINT CONCAT(N'08_demo_data_integrity: 8 kontrol tamam; durumlar: ', @summary);
GO
