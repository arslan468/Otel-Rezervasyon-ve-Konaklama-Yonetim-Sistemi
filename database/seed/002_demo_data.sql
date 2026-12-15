/*
================================================================================
  002_demo_data.sql — ÖRNEK (DEMO) HAREKET VERİSİ ÜRETİCİSİ
================================================================================
  NE YAPAR?
    001_catalog.sql'in kurduğu 4 otel ve 80 oda üzerine gerçekçi hareket verisi üretir:
      - otel başına 50 misafir (toplam 200)
      - oda başına 10 rezervasyon (toplam 800, otel başına 200), bugünden ~60 gün öncesinden
        ~40 gün sonrasına yayılmış, aynı odada asla çakışmayan tarihlerle
      - her rezervasyonun gece fiyatları (fn_night_prices ile, sezonlar dahil)
      - durumlar: COMPLETED, CHECKED_IN, CONFIRMED, PENDING, CANCELLED, EXPIRED, NO_SHOW
      - ödemeler (nakit / kart / havale), iptallerde %50 iade, konaklamalar, ek hizmetler,
        check-out ödemeleri ve tamamlanmış temizlik işleri (7. gün)
    Sunumda "boş liste" yerine dolu ekranlar, raporlar (8. gün) ve indeks ölçümleri için veri.
  NEDEN RASTGELE DEĞİL, FORMÜLLE?
    RAND() her çalıştırmada farklı veri üretirdi; hata ayıklamak ve testleri tekrarlamak
    zorlaşırdı. Burada her değer oda id'si ve sıra numarasından (k) mod (%) aritmetiğiyle
    hesaplanır: aynı veritabanında her seferinde AYNI dağılım çıkar, ama yine de çeşitlidir.
    Tarihler ise "bugün"e göreli: demo hangi gün yapılırsa yapılsın geçmiş ve gelecek dolu olur.
  NEDEN DOĞRUDAN INSERT/UPDATE (procedure değil)?
    usp_create_reservation_hold geçmiş tarihe rezervasyon açmaz (doğru bir iş kuralı). Geçmiş
    veriyi kurmak için tablolara doğrudan yazılır, AMA trigger'lar açık kalır: her rezervasyon
    PENDING doğar ve durum makinesindeki sırayla ilerletilir (V003), kilitler trigger'dan gelir,
    ödeme kuralları (V004) denetlenir. Yani demo veri de canlı veriyle aynı kurallardan geçer.
  TEKRAR ÇALIŞTIRILABİLİR Mİ?
    Evet: 'DEMO-' ile başlayan rezervasyon varsa hiçbir şey yapmadan çıkar.
  KAYNAK İŞARETİ
    sp_set_session_context 'source' = 'SEED': V004 audit trigger'ları bu kayıtları SEED olarak
    loglar; işlem geçmişi ekranında demo verisi gerçek işlemlerden ayrılır.
  BAĞLANTILAR
    - Önkoşul: seed/001_catalog.sql (oteller, odalar, fiyatlar, personel, ödeme yöntemleri).
    - Test: database/tests/08_demo_data_integrity.sql (bütünlük kontrolleri).
    - 7. gün: konaklama bölümü V007/V008 trigger'larına göre tur tur yazıldı; oda durumları
      (OCCUPIED / CLEANING / AVAILABLE) ve temizlik işleri trigger'lardan gelir.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;   -- herhangi bir hata tüm demo yüklemesini geri alsın (yarım veri kalmasın)

IF EXISTS (SELECT 1 FROM dbo.reservations WHERE reservation_code LIKE 'DEMO-%')
BEGIN
    PRINT N'002_demo_data: demo verisi zaten var, atlandı';
    RETURN;
END
IF (SELECT COUNT(*) FROM dbo.hotels WHERE code IN ('IST', 'ANK', 'SIV', 'CNK')) <> 4
    THROW 50000, N'Önce seed/001_catalog.sql çalışmalı (4 otel bulunamadı).', 1;

-- Audit trigger'ları bu oturumdaki değişiklikleri SEED kaynağıyla loglasın.
EXEC sp_set_session_context N'source', 'SEED';

DECLARE @nowUtc datetime2(3) = SYSUTCDATETIME();
DECLARE @today  date         = CAST(dbo.fn_istanbul_now() AS date);

BEGIN TRANSACTION;

-- -----------------------------------------------------------------------------
-- 1) Sistem kullanıcısı: reservations.created_by_user_id NOT NULL olduğu için demo
--    rezervasyonları "oluşturan" bir hesap gerekir. Genel müdürün personel kaydına bağlı,
--    is_active = 0 ve parolası geçersiz bir hash: bu hesapla kimse giriş YAPAMAZ.
--    Gerçek demo giriş hesapları 10. günde BCrypt parolalarla eklenecek.
-- -----------------------------------------------------------------------------
DECLARE @seedUser int, @managerStaff int;
SELECT @managerStaff = id FROM dbo.staff WHERE job_title = 'MANAGER' AND hotel_id IS NULL;
SELECT @seedUser = id FROM dbo.users WHERE email = N'sistem@anadoluhotels.local';
IF @seedUser IS NULL
BEGIN
    INSERT INTO dbo.users (email, password_hash, role, staff_id, is_active)
    VALUES (N'sistem@anadoluhotels.local', '!giris-kapali', 'ADMIN', @managerStaff, 0);
    SET @seedUser = SCOPE_IDENTITY();
END

-- -----------------------------------------------------------------------------
-- 2) Misafirler: otel başına 50. Ad/soyad küçük listelerden mod ile seçilir.
--    Kimlik numarası 11 hane ve benzersiz: 1 + otel id (3 hane) + sıra (7 hane).
-- -----------------------------------------------------------------------------
DECLARE @first TABLE (i int, name nvarchar(80));
INSERT INTO @first VALUES (0,N'Ahmet'),(1,N'Ayşe'),(2,N'Mehmet'),(3,N'Fatma'),(4,N'Mustafa'),(5,N'Emine'),
                          (6,N'Ali'),(7,N'Hatice'),(8,N'Hüseyin'),(9,N'Zeynep'),(10,N'Can'),(11,N'Elif');
DECLARE @last TABLE (i int, name nvarchar(80));
INSERT INTO @last VALUES (0,N'Yılmaz'),(1,N'Kaya'),(2,N'Demir'),(3,N'Şahin'),(4,N'Çelik'),(5,N'Yıldız'),
                         (6,N'Aydın'),(7,N'Öztürk'),(8,N'Arslan'),(9,N'Doğan'),(10,N'Kılıç'),(11,N'Aslan'),(12,N'Koç');

INSERT INTO dbo.guests (first_name, last_name, document_type, document_country, document_number, birth_date, phone, email)
SELECT f.name, l.name, 'NATIONAL_ID', 'TR',
       CONCAT('1', RIGHT(CONCAT('000', h.id), 3), RIGHT(CONCAT('0000000', g.value), 7)),
       DATEADD(day, (h.id * 997 + g.value * 389) % 18000, '1955-01-01'),      -- 1955–2004 arası doğum
       CONCAT(N'+90 530 ', RIGHT(CONCAT('000', h.id), 3), N' ', RIGHT(CONCAT('0000', g.value), 4)),
       -- COLLATE Latin1: Turkish_CI_AS'ta LOWER('I') noktasız 'ı' verir ("misafirıst1"); demo
       -- misafir hesabı (DemoAccountInitializer) "misafirist1@ornek.local" arar. Kod ASCII kalsın diye
       -- küçültme Türkçe olmayan kuralla yapılır. (16. günde CI'daki Postman testi yakaladı.)
       CONCAT(N'misafir', LOWER(h.code COLLATE Latin1_General_100_CI_AS), g.value, N'@ornek.local')
FROM dbo.hotels AS h
CROSS APPLY GENERATE_SERIES(1, 50) AS g
JOIN @first AS f ON f.i = (h.id + g.value) % 12
JOIN @last  AS l ON l.i = (h.id * 3 + g.value * 5) % 13
WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK');

-- Otel + sıra -> misafir id eşlemesi (kimlik numarasından geri bulunur).
CREATE TABLE #guests (hotel_id int, n int, guest_id int, PRIMARY KEY (hotel_id, n));
INSERT INTO #guests (hotel_id, n, guest_id)
SELECT h.id, g.value, gu.id
FROM dbo.hotels AS h
CROSS APPLY GENERATE_SERIES(1, 50) AS g
JOIN dbo.guests AS gu
     ON gu.document_type = 'NATIONAL_ID' AND gu.document_country = 'TR'
    AND gu.document_number = CONCAT('1', RIGHT(CONCAT('000', h.id), 3), RIGHT(CONCAT('0000000', g.value), 7))
WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK');

-- -----------------------------------------------------------------------------
-- 3) Rezervasyon planı: her oda için k = 0..9 sırayla 10 rezervasyon.
--    len (gece) = 1..5, gap (sonraki rezervasyona boş gün) = 4..10. Bir rezervasyonun girişi,
--    öncekilerin (len + gap) toplamı kadar ileridedir; gap >= 4 olduğu için aynı odada çakışma
--    OLAMAZ (V003 trigger'ı zaten reddederdi). SUM() OVER (... ROWS UNBOUNDED PRECEDING) =
--    "kümülatif toplam" (window function).
-- -----------------------------------------------------------------------------
CREATE TABLE #plan (
    room_id int, room_type_id int, hotel_id int, hotel_code varchar(10), capacity tinyint, k int,
    check_in date, check_out date, party tinyint, guest_id int, target varchar(20), paid bit,
    code varchar(20), created_at datetime2(3), res_id int NULL);

WITH s AS (
    SELECT r.id AS room_id, rt.id AS room_type_id, h.id AS hotel_id, h.code AS hotel_code, rt.capacity,
           g.value AS k,
           1 + (r.id * 7 + g.value * 3) % 5  AS len,
           4 + (r.id * 5 + g.value * 11) % 7 AS gap
    FROM dbo.rooms      AS r
    JOIN dbo.room_types AS rt ON rt.id = r.room_type_id
    JOIN dbo.hotels     AS h  ON h.id  = rt.hotel_id
    CROSS APPLY GENERATE_SERIES(0, 9) AS g
    WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK')),
t AS (
    SELECT s.*,
           SUM(len + gap) OVER (PARTITION BY room_id ORDER BY k ROWS UNBOUNDED PRECEDING) - (len + gap) AS offset_days
    FROM s),
d AS (
    SELECT t.*,
           DATEADD(day, -60 + room_id % 7 + offset_days, @today) AS ci
    FROM t)
INSERT INTO #plan (room_id, room_type_id, hotel_id, hotel_code, capacity, k, check_in, check_out, party,
                   guest_id, target, paid, code, created_at)
SELECT d.room_id, d.room_type_id, d.hotel_id, d.hotel_code, d.capacity, d.k,
       d.ci, DATEADD(day, d.len, d.ci),
       1 + (d.room_id + d.k) % d.capacity,                                   -- 1..kapasite kişi
       gm.guest_id,
       -- Hedef durum: geçmiş / şu an / gelecek ve k'ya göre dağıtılır.
       CASE
         WHEN DATEADD(day, d.len, d.ci) <= @today THEN                        -- tamamen geçmiş
              -- Geçmiş slotlar küçük k'lardır (0..5 civarı); dağılım k % 4 ve oda id'siyle yapılır.
              CASE WHEN d.k % 4 = 1 AND d.room_id % 3 = 0 THEN 'NO_SHOW'
                   WHEN d.k % 4 = 2 AND d.room_id % 3 = 1 THEN 'CANCELLED'
                   WHEN d.k % 4 = 3 AND d.room_id % 5 = 0 THEN 'EXPIRED'
                   ELSE 'COMPLETED' END
         WHEN d.ci <= @today THEN 'CHECKED_IN'                                -- şu an otelde
         ELSE                                                                 -- gelecek
              CASE WHEN d.k % 10 = 3 THEN 'CANCELLED'
                   WHEN d.k % 10 = 5 THEN 'EXPIRED'
                   WHEN d.k % 10 = 8 AND d.room_id % 4 = 0 THEN 'PENDING'
                   ELSE 'CONFIRMED' END
       END,
       CASE WHEN d.room_id % 2 = 0 THEN 1 ELSE 0 END,                        -- iptallerin yarısı ödenmiş
       CONCAT('DEMO-', d.hotel_code, '-', RIGHT(CONCAT('0000', ROW_NUMBER() OVER (PARTITION BY d.hotel_id ORDER BY d.ci, d.room_id)), 4)),
       -- Rezervasyon girişten 10–29 gün önce yapılmış gibi; ama gelecekte olamaz.
       CASE WHEN DATEADD(day, -(10 + d.k % 20), CAST(d.ci AS datetime2(3))) > @nowUtc
            THEN DATEADD(minute, -40, @nowUtc)
            ELSE DATEADD(day, -(10 + d.k % 20), CAST(d.ci AS datetime2(3))) END
FROM d
JOIN #guests AS gm ON gm.hotel_id = d.hotel_id AND gm.n = 1 + (d.room_id * 3 + d.k * 7) % 50;

-- PENDING kalacaklar "şimdi" yapılmış olsun ki 30 dakikalık süreleri dolmamış olsun.
UPDATE #plan SET created_at = @nowUtc WHERE target = 'PENDING';

-- -----------------------------------------------------------------------------
-- 4) Rezervasyonlar: hepsi PENDING doğar (V003 kuralı). Tek INSERT ile 800 satır;
--    V003 trigger'ı tüm gecelerin kilitlerini, V004 trigger'ı 800 audit satırını yazar.
-- -----------------------------------------------------------------------------
INSERT INTO dbo.reservations (reservation_code, booker_guest_id, room_id, check_in_date, check_out_date,
                              party_size, hold_expires_at, created_by_user_id, created_at)
SELECT code, guest_id, room_id, check_in, check_out, party, DATEADD(minute, 30, created_at), @seedUser, created_at
FROM #plan;

UPDATE p SET res_id = r.id
FROM #plan AS p JOIN dbo.reservations AS r ON r.reservation_code = p.code;

-- Rezervasyonu yapan misafir aynı zamanda 1. konaklayan.
INSERT INTO dbo.reservation_guests (reservation_id, guest_id, position)
SELECT res_id, guest_id, 1 FROM #plan;

-- Gece fiyatları: aynı fiyat fonksiyonu (sezonlar dahil), snapshot olarak.
INSERT INTO dbo.reservation_nights (reservation_id, night_date, unit_price, season_price_id)
SELECT p.res_id, np.night_date, np.unit_price, np.season_price_id
FROM #plan AS p
CROSS APPLY dbo.fn_night_prices(p.room_type_id, p.check_in, p.check_out) AS np;

-- -----------------------------------------------------------------------------
-- 5) Ödeme ve onay: onaylanacak her rezervasyon için ROOM_PAYMENT işlemi + tek CHARGE.
--    Yöntem rezervasyon id'sine göre döner: nakit / kart / havale.
-- -----------------------------------------------------------------------------
CREATE TABLE #confirm (res_id int PRIMARY KEY);
INSERT INTO #confirm (res_id)
SELECT res_id FROM #plan
WHERE target IN ('CONFIRMED', 'CHECKED_IN', 'COMPLETED', 'NO_SHOW')
   OR (target = 'CANCELLED' AND paid = 1);

INSERT INTO dbo.payment_operations (reservation_id, operation_type, created_at)
SELECT p.res_id, 'ROOM_PAYMENT', DATEADD(minute, 10, p.created_at)
FROM #plan AS p JOIN #confirm AS c ON c.res_id = p.res_id;

INSERT INTO dbo.payments (operation_id, stay_id, payment_method_id, entry_type, amount, created_at)
SELECT po.id, NULL, pm.id, 'CHARGE',
       (SELECT SUM(unit_price) FROM dbo.reservation_nights WHERE reservation_id = po.reservation_id),
       po.created_at
FROM dbo.payment_operations AS po
JOIN #confirm AS c ON c.res_id = po.reservation_id
JOIN dbo.payment_methods AS pm
     ON pm.code = CASE po.reservation_id % 3 WHEN 0 THEN 'CASH' WHEN 1 THEN 'CARD' ELSE 'BANK_TRANSFER' END
WHERE po.operation_type = 'ROOM_PAYMENT';

UPDATE r SET status = 'CONFIRMED', confirmed_at = DATEADD(minute, 10, p.created_at)
FROM dbo.reservations AS r
JOIN #plan AS p ON p.res_id = r.id
JOIN #confirm AS c ON c.res_id = r.id;

-- -----------------------------------------------------------------------------
-- 6) Kapanan durumlar
-- -----------------------------------------------------------------------------
-- 6a) EXPIRED: ödenmemiş blokajlar (PENDING -> EXPIRED); trigger kilitleri siler.
UPDATE r SET status = 'EXPIRED'
FROM dbo.reservations AS r JOIN #plan AS p ON p.res_id = r.id
WHERE p.target = 'EXPIRED';

-- 6b) Ödenmiş iptaller: rezervasyondan 2 gün sonra iptal edilmiş sayılır => %50 iade
--     (usp_cancel_reservation ile aynı oran). LEAST (SQL Server 2022): iki değerden küçüğü;
--     iptal zamanı "şimdi"den ileri olamaz (yakın tarihli rezervasyonlarda).
INSERT INTO dbo.payment_operations (reservation_id, operation_type, created_at)
SELECT p.res_id, 'CANCELLATION', LEAST(DATEADD(day, 2, p.created_at), @nowUtc)
FROM #plan AS p WHERE p.target = 'CANCELLED' AND p.paid = 1;

INSERT INTO dbo.payments (operation_id, stay_id, payment_method_id, entry_type, amount, original_payment_id, created_at)
SELECT co.id, NULL, ch.payment_method_id, 'REFUND', ROUND(ch.amount * 0.50, 2), ch.id, co.created_at
FROM dbo.payment_operations AS co
JOIN #plan AS p ON p.res_id = co.reservation_id AND p.target = 'CANCELLED' AND p.paid = 1
JOIN dbo.payment_operations AS ro ON ro.reservation_id = co.reservation_id AND ro.operation_type = 'ROOM_PAYMENT'
JOIN dbo.payments AS ch ON ch.operation_id = ro.id AND ch.entry_type = 'CHARGE'
WHERE co.operation_type = 'CANCELLATION';

UPDATE r SET status = 'CANCELLED', cancelled_at = LEAST(DATEADD(day, 2, p.created_at), @nowUtc),
             cancellation_reason = N'Misafir planını değiştirdi'
FROM dbo.reservations AS r JOIN #plan AS p ON p.res_id = r.id
WHERE p.target = 'CANCELLED';

-- 6c) NO_SHOW: onaylı ama gelmemiş; iade yok.
UPDATE r SET status = 'NO_SHOW', cancellation_reason = N'Misafir gelmedi'
FROM dbo.reservations AS r JOIN #plan AS p ON p.res_id = r.id
WHERE p.target = 'NO_SHOW';

-- -----------------------------------------------------------------------------
-- 7) Konaklamalar, check-out ve temizlik — TUR TUR (k = 0..9), kronolojik sırayla.
--    NEDEN TUR TUR? 7. günden beri oda durumunu tr_stays_room_status (V007) ve
--    tr_cleaning_tasks_room_status (V008) trigger'ları yönetiyor:
--      - check-in (stays INSERT) yalnızca AVAILABLE odaya yapılabilir -> oda OCCUPIED,
--      - check-out (actual_check_out_at dolar) -> oda CLEANING + PENDING temizlik işi,
--      - temizlik DONE -> oda tekrar AVAILABLE.
--    Aynı odanın 10 konaklamasını tek INSERT'le yazsaydık ikinci konaklama "oda dolu" (51003)
--    hatası alırdı. Bu yüzden her turda her odanın EN FAZLA bir konaklaması işlenir: giriş ->
--    hizmetler -> (COMPLETED ise) çıkış -> temizlik bitti. Bir sonraki tura oda yine AVAILABLE
--    girer. Böylece demo verisi de gerçek hayattaki sırayla, trigger'lar AÇIKKEN kurulur ve oda
--    durumları elle değil trigger'larla oluşur (6. gündeki elle "OCCUPIED" satırı kaldırıldı).
-- -----------------------------------------------------------------------------
-- Her otelin işi yapan personeli: ilk resepsiyonist (giriş/çıkış) ve ilk kat görevlisi (temizlik).
CREATE TABLE #reception (hotel_id int PRIMARY KEY, staff_id int);
INSERT INTO #reception (hotel_id, staff_id)
SELECT hotel_id, MIN(id) FROM dbo.staff WHERE job_title = 'RECEPTION' AND is_active = 1 GROUP BY hotel_id;

CREATE TABLE #housekeeping (hotel_id int PRIMARY KEY, staff_id int);
INSERT INTO #housekeeping (hotel_id, staff_id)
SELECT hotel_id, MIN(id) FROM dbo.staff WHERE job_title = 'HOUSEKEEPING' AND is_active = 1 GROUP BY hotel_id;

DECLARE @k int = 0;
WHILE @k <= 9
BEGIN
    -- 7a) Check-in: giriş günü 14.00 İstanbul (= 11.00 UTC). Trigger odayı OCCUPIED yapar.
    --     Bugün giriş yapan ve seed 14.00'ten ÖNCE çalışıyorsa 14.00 gelecekte kalır; o zaman
    --     check-in "30 dk önce" sayılır. Yoksa check-out anı (şimdi) check-in'den önce kalır ve
    --     CK_stays_checkout_after_checkin ihlal edilirdi (16. günde CI'daki Postman testi yakaladı).
    INSERT INTO dbo.stays (reservation_id, actual_check_in_at, check_in_staff_id, created_at)
    SELECT p.res_id, x.check_in_at, rc.staff_id, x.check_in_at
    FROM #plan AS p JOIN #reception AS rc ON rc.hotel_id = p.hotel_id
    CROSS APPLY (SELECT IIF(DATEADD(hour, 11, CAST(p.check_in AS datetime2(3))) > DATEADD(minute, -30, @nowUtc),
                            DATEADD(minute, -30, @nowUtc),
                            DATEADD(hour, 11, CAST(p.check_in AS datetime2(3)))) AS check_in_at) AS x
    WHERE p.k = @k AND p.target IN ('CHECKED_IN', 'COMPLETED');

    -- 7b) Ön ödeme check-in'de konaklamaya bağlanır (usp_check_in ile aynı adım;
    --     V004 tr_payments_validate: stay_id yalnızca NULL'dan bir değere geçebilir).
    UPDATE pay SET stay_id = s.id
    FROM dbo.payments AS pay
    JOIN dbo.payment_operations AS po ON po.id = pay.operation_id AND po.operation_type = 'ROOM_PAYMENT'
    JOIN dbo.stays AS s ON s.reservation_id = po.reservation_id
    JOIN #plan AS p ON p.res_id = s.reservation_id AND p.k = @k
    WHERE pay.stay_id IS NULL;

    -- 7c) Ek hizmetler: konaklamaların yarısında kahvaltı (kişi x gece), beşte birinde spa.
    --     Birim fiyat o anki katalog fiyatından kopyalanır (usp_add_stay_service ile aynı kural).
    INSERT INTO dbo.stay_services (stay_id, extra_service_id, quantity, unit_price, served_at, added_by_staff_id)
    SELECT s.id, es.id, p.party * DATEDIFF(day, p.check_in, p.check_out), es.unit_price,
           IIF(DATEADD(hour, 6, s.actual_check_in_at) > @nowUtc, @nowUtc, DATEADD(hour, 6, s.actual_check_in_at)), rc.staff_id
    FROM dbo.stays AS s
    JOIN #plan AS p ON p.res_id = s.reservation_id AND p.k = @k
    JOIN #reception AS rc ON rc.hotel_id = p.hotel_id
    JOIN dbo.extra_services AS es ON es.hotel_id = p.hotel_id AND es.code = 'BREAKFAST'
    WHERE p.res_id % 2 = 0
    UNION ALL
    SELECT s.id, es.id, 1, es.unit_price, IIF(DATEADD(hour, 8, s.actual_check_in_at) > @nowUtc, @nowUtc, DATEADD(hour, 8, s.actual_check_in_at)), rc.staff_id
    FROM dbo.stays AS s
    JOIN #plan AS p ON p.res_id = s.reservation_id AND p.k = @k
    JOIN #reception AS rc ON rc.hotel_id = p.hotel_id
    JOIN dbo.extra_services AS es ON es.hotel_id = p.hotel_id AND es.code = 'SPA'
    WHERE p.res_id % 5 = 0;

    -- 7d) Check-out (yalnızca COMPLETED): çıkış günü 12.00 İstanbul (= 09.00 UTC).
    --     Trigger odayı CLEANING yapar ve created_at = çıkış zamanı olan PENDING temizlik işi açar.
    --     Çıkış bugünse ve saat 12.00'yi geçmediyse çıkış "40 dk önce" sayılır (gelecek zamanlı kayıt olmasın).
    --     Sıra korunur: çıkış (-40) < temizlik başlar (-36) < biter (-35) < aynı odaya bugünkü giriş (-30).
    UPDATE s SET actual_check_out_at = IIF(DATEADD(hour, 9, CAST(p.check_out AS datetime2(3))) > DATEADD(minute, -40, @nowUtc),
                                           DATEADD(minute, -40, @nowUtc),
                                           DATEADD(hour, 9, CAST(p.check_out AS datetime2(3)))),
                 check_out_staff_id = rc.staff_id
    FROM dbo.stays AS s
    JOIN #plan AS p ON p.res_id = s.reservation_id AND p.k = @k
    JOIN #reception AS rc ON rc.hotel_id = p.hotel_id
    WHERE p.target = 'COMPLETED';

    -- 7e) Temizlik: kat görevlisi çıkıştan 1 saat sonra başlar, 2 saat sonra bitirir.
    --     DONE geçişi tr_cleaning_tasks_room_status ile odayı AVAILABLE yapar; sonraki turda
    --     aynı odaya yeni misafir girebilir. (Açık iş yalnızca bu turun çıkışlarından gelir.)
    UPDATE ct SET status = 'DONE', assigned_staff_id = hk.staff_id,
                  started_at   = IIF(DATEADD(hour, 1, ct.created_at) > DATEADD(minute, -36, @nowUtc),
                                     DATEADD(minute, -36, @nowUtc), DATEADD(hour, 1, ct.created_at)),
                  completed_at = IIF(DATEADD(hour, 2, ct.created_at) > DATEADD(minute, -35, @nowUtc),
                                     DATEADD(minute, -35, @nowUtc), DATEADD(hour, 2, ct.created_at))
    FROM dbo.cleaning_tasks AS ct
    JOIN dbo.rooms AS rm ON rm.id = ct.room_id
    JOIN dbo.room_types AS rt ON rt.id = rm.room_type_id
    JOIN #housekeeping AS hk ON hk.hotel_id = rt.hotel_id
    WHERE ct.status = 'PENDING'
      AND ct.room_id IN (SELECT room_id FROM #plan WHERE k = @k AND target = 'COMPLETED');

    SET @k += 1;
END

-- -----------------------------------------------------------------------------
-- 8) Rezervasyon durumları: CONFIRMED -> CHECKED_IN -> COMPLETED (V003 durum makinesi sırası).
--    Durum geçişi kilitleri değiştirmez (dört durum da kilit tutar); bu yüzden döngüden sonra
--    toplu yapılabilir.
-- -----------------------------------------------------------------------------
UPDATE r SET status = 'CHECKED_IN'
FROM dbo.reservations AS r JOIN #plan AS p ON p.res_id = r.id
WHERE p.target IN ('CHECKED_IN', 'COMPLETED');

UPDATE r SET status = 'COMPLETED'
FROM dbo.reservations AS r JOIN #plan AS p ON p.res_id = r.id
WHERE p.target = 'COMPLETED';

-- -----------------------------------------------------------------------------
-- 9) Check-out ödemeleri: hizmet borcu CHECKOUT işlemiyle kartla tahsil edilir (oda bedeli
--    önceden ödendi). usp_check_out'taki "bakiye > 0 ise CHECKOUT işlemi" kuralının aynısı:
--    hizmeti olmayan konaklamada sıfır tutarlı ödeme satırı yazılmaz.
-- -----------------------------------------------------------------------------
INSERT INTO dbo.payment_operations (reservation_id, operation_type, created_at)
SELECT p.res_id, 'CHECKOUT', DATEADD(hour, 9, CAST(p.check_out AS datetime2(3)))
FROM #plan AS p
WHERE p.target = 'COMPLETED'
  AND EXISTS (SELECT 1 FROM dbo.stays s JOIN dbo.stay_services ss ON ss.stay_id = s.id WHERE s.reservation_id = p.res_id);

INSERT INTO dbo.payments (operation_id, stay_id, payment_method_id, entry_type, amount, received_by_staff_id, created_at)
SELECT po.id, s.id, pm.id, 'CHARGE',
       (SELECT SUM(ss.quantity * ss.unit_price) FROM dbo.stay_services ss WHERE ss.stay_id = s.id AND ss.status = 'ACTIVE'),
       s.check_out_staff_id, po.created_at
FROM dbo.payment_operations AS po
JOIN dbo.stays AS s ON s.reservation_id = po.reservation_id
JOIN dbo.payment_methods AS pm ON pm.code = 'CARD'
WHERE po.operation_type = 'CHECKOUT'
  AND po.reservation_id IN (SELECT res_id FROM #plan);

COMMIT TRANSACTION;

EXEC sp_set_session_context N'source', NULL;   -- oturumu temizle

DECLARE @resCount int = (SELECT COUNT(*) FROM #plan);
DECLARE @guestCount int = (SELECT COUNT(*) FROM #guests);
PRINT CONCAT(N'002_demo_data: ', @guestCount, N' misafir, ', @resCount, N' rezervasyon (gece fiyatları, ödemeler, iptaller, konaklamalar) yüklendi');
