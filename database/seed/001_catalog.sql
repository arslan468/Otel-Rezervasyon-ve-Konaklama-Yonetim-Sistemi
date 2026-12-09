/*
================================================================================
  seed/001_catalog.sql — KATALOG ÖRNEK VERİSİ (4 OTEL)
================================================================================
  NE YAPAR?
    Sistemin çalışması için gereken sabit/katalog verisini yükler:
      - 4 otel: İstanbul (IST), Ankara (ANK), Sivas (SIV), Çankırı (CNK)  -> çoklu otel ek puanı
      - Her otelde 3 oda tipi: Standart (2 kişi), Deluxe (3 kişi), Suit (4 kişi) = 12 oda tipi
      - Her otelde 20 oda: 10 Standart (1. kat), 6 Deluxe (2. kat), 4 Suit (3. kat) = 80 oda
        (PDF: en az 20 oda — her otel tek başına bu şartı sağlar)
      - Sezon fiyatları 2025–2027: Yaz (Haz–Ağu) ve Yılbaşı (24 Ara–2 Oca) dönemleri
      - Her otelde 4 ek hizmet: kahvaltı, spa, otopark, oda servisi (PDF'teki örnekler)
      - Ödeme yöntemleri: nakit, kart (PDF), havale (ek)
      - Olanaklar (Wi-Fi, otopark...) ve otellere dağılımı
      - Personel: 1 genel yönetici + her otelde 2 resepsiyon, 3 kat görevlisi

  NE YAPMAZ?
    - Misafir ve rezervasyon üretmez: 6. gündeki scripts/generate_demo_data.py üretir
      (otel başına 50 misafir, 200 rezervasyon — PDF şartı).
    - Kullanıcı hesabı (users) açmaz: şifreler BCrypt ile hash'lenmeli; bunu 10. gündeki
      backend DemoAccountInitializer yapar. SQL dosyasına şifre yazılmaz.

  NEDEN SET-BASED (TOPLU) INSERT?
    80 odayı tek tek INSERT yazmak yerine sayı üreteci (GENERATE_SERIES) ve JOIN ile tek
    komutta üretiyoruz. Hem kısa hem de hatasız (oda numaraları formülle üretilir).

  TEKRAR ÇALIŞTIRILIRSA?
    Oteller zaten varsa hiçbir şey yapmadan çıkar (RETURN). Bu yüzden dosya TEK BATCH'tir
    (içinde GO yok): RETURN yalnızca bulunduğu batch'i sonlandırır.

  BAĞLANTI: scripts/migrate.py seed  ->  tests/03_catalog_seed.sql bu veriyi doğrular.
  Tüm adres, telefon ve kişi bilgileri SENTETİKTİR (gerçek kişi/kurum değildir).
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;  -- herhangi bir INSERT hata verirse tüm yükleme geri alınsın

IF EXISTS (SELECT 1 FROM dbo.hotels WHERE code IN ('IST', 'ANK', 'SIV', 'CNK'))
BEGIN
    PRINT N'001_catalog: katalog zaten yüklü, atlandı';
    RETURN;
END

BEGIN TRANSACTION;

-- -----------------------------------------------------------------------------
-- 1) Oteller. price_factor bir sütun değildir; aşağıda şehir bazlı fiyat farkı için
--    geçici tabloda tutulur (İstanbul en pahalı, Çankırı en uygun).
-- -----------------------------------------------------------------------------
DECLARE @hotel_seed TABLE (code varchar(10), name nvarchar(120), city nvarchar(60), address nvarchar(300),
                           phone nvarchar(25), email nvarchar(254), description nvarchar(2000), price_factor decimal(4,2));
INSERT INTO @hotel_seed VALUES
 ('IST', N'Anadolu İstanbul', N'İstanbul', N'Demo Cad. No:1 Beyoğlu, İstanbul', N'+90 212 000 00 01', N'istanbul@anadoluhotels.test',
  N'Tarihi yarımadaya yakın, iş ve tatil için şehir oteli.', 1.60),
 ('ANK', N'Anadolu Ankara',   N'Ankara',   N'Demo Bulvarı No:2 Çankaya, Ankara', N'+90 312 000 00 02', N'ankara@anadoluhotels.test',
  N'Kızılay''a yakın, toplantı salonlu iş oteli.', 1.20),
 ('SIV', N'Anadolu Sivas',    N'Sivas',    N'Demo Sok. No:3 Merkez, Sivas',      N'+90 346 000 00 03', N'sivas@anadoluhotels.test',
  N'Tarihi Selçuklu eserlerine yürüme mesafesinde.', 1.00),
 ('CNK', N'Anadolu Çankırı',  N'Çankırı',  N'Demo Cad. No:4 Merkez, Çankırı',    N'+90 376 000 00 04', N'cankiri@anadoluhotels.test',
  N'Tuz mağarasına yakın, sakin butik otel.', 0.90);

INSERT INTO dbo.hotels (code, name, city, address, phone, contact_email, description)
SELECT code, name, city, address, phone, email, description FROM @hotel_seed;

-- -----------------------------------------------------------------------------
-- 2) Oda tipleri: her otel × 3 tip = 12 satır (CROSS JOIN: her otel her tiple eşleşir).
--    Temel fiyat = tipin taban fiyatı × şehir katsayısı. Kapasite 2/3/4 (sözleşme 4.1).
-- -----------------------------------------------------------------------------
DECLARE @type_seed TABLE (code varchar(20), name nvarchar(80), capacity tinyint, base decimal(12,2), description nvarchar(1000));
INSERT INTO @type_seed VALUES
 ('STANDARD', N'Standart Oda', 2, 1500, N'Çift kişilik yatak, çalışma masası, duş.'),
 ('DELUXE',   N'Deluxe Oda',   3, 2400, N'Geniş oda, oturma köşesi, şehir manzarası.'),
 ('SUITE',    N'Suit',         4, 4000, N'Ayrı yatak odası ve salon, küvet, en üst kat.');

INSERT INTO dbo.room_types (hotel_id, code, name, capacity, description, base_price)
SELECT h.id, t.code, t.name, t.capacity, t.description, CAST(ROUND(t.base * hs.price_factor, 0) AS decimal(12,2))
FROM dbo.hotels h
JOIN @hotel_seed hs ON hs.code = h.code
CROSS JOIN @type_seed t;

-- -----------------------------------------------------------------------------
-- 3) Odalar: her otelde 10 Standart (101–110), 6 Deluxe (201–206), 4 Suit (301–304).
--    GENERATE_SERIES(1, n) 1'den n'e sayı üretir; oda no = kat × 100 + sıra.
--    opened_on: odanın envantere katıldığı gün; 2025 başı (geçmiş örnek rezervasyonlar için).
-- -----------------------------------------------------------------------------
DECLARE @room_plan TABLE (type_code varchar(20), floor_number smallint, room_count int);
INSERT INTO @room_plan VALUES ('STANDARD', 1, 10), ('DELUXE', 2, 6), ('SUITE', 3, 4);

INSERT INTO dbo.rooms (room_type_id, room_number, floor_number, opened_on)
SELECT rt.id,
       CAST(p.floor_number * 100 + s.value AS varchar(10)),
       p.floor_number,
       '2025-01-01'
FROM dbo.room_types rt
JOIN dbo.hotels h ON h.id = rt.hotel_id AND h.code IN ('IST', 'ANK', 'SIV', 'CNK')
JOIN @room_plan p ON p.type_code = rt.code
CROSS APPLY GENERATE_SERIES(1, p.room_count) AS s;

-- -----------------------------------------------------------------------------
-- 4) Sezon fiyatları: her oda tipi için 2025, 2026, 2027 yıllarında
--      Yaz     : [1 Haziran, 1 Eylül)    temel fiyat × 1.40
--      Yılbaşı : [24 Aralık, 2 Ocak)     temel fiyat × 1.60
--    Sezon dışındaki gecelerde oda tipinin base_price'ı geçerlidir.
--    Aralıklar [başlangıç, bitiş) olduğu için çakışmazlar (bitiş günü dahil değil).
-- -----------------------------------------------------------------------------
DECLARE @season_seed TABLE (name nvarchar(80), start_date date, end_date date, factor decimal(4,2));
INSERT INTO @season_seed VALUES
 (N'Yaz 2025', '2025-06-01', '2025-09-01', 1.40), (N'Yılbaşı 2025', '2025-12-24', '2026-01-02', 1.60),
 (N'Yaz 2026', '2026-06-01', '2026-09-01', 1.40), (N'Yılbaşı 2026', '2026-12-24', '2027-01-02', 1.60),
 (N'Yaz 2027', '2027-06-01', '2027-09-01', 1.40);

INSERT INTO dbo.season_prices (room_type_id, name, start_date, end_date, nightly_price)
SELECT rt.id, s.name, s.start_date, s.end_date, CAST(ROUND(rt.base_price * s.factor, 0) AS decimal(12,2))
FROM dbo.room_types rt
JOIN dbo.hotels h ON h.id = rt.hotel_id AND h.code IN ('IST', 'ANK', 'SIV', 'CNK')
CROSS JOIN @season_seed s;

-- -----------------------------------------------------------------------------
-- 5) Ek hizmetler (PDF: kahvaltı, spa, otopark, oda servisi). Fiyat × şehir katsayısı.
--    Resepsiyon konaklama sırasında bunları stay_services'e ekler (7. gün).
-- -----------------------------------------------------------------------------
DECLARE @service_seed TABLE (code varchar(30), name nvarchar(80), price decimal(12,2));
INSERT INTO @service_seed VALUES
 ('BREAKFAST', N'Açık büfe kahvaltı', 350), ('SPA', N'Spa (1 seans)', 900),
 ('PARKING', N'Otopark (1 gün)', 200), ('ROOM_SERVICE', N'Oda servisi', 450);

INSERT INTO dbo.extra_services (hotel_id, code, name, unit_price)
SELECT h.id, s.code, s.name, CAST(ROUND(s.price * hs.price_factor, 0) AS decimal(12,2))
FROM dbo.hotels h
JOIN @hotel_seed hs ON hs.code = h.code
CROSS JOIN @service_seed s;

-- -----------------------------------------------------------------------------
-- 6) Ödeme yöntemleri (PDF: nakit, kart). Tüm ödemeler demodur (payments.is_demo = 1).
-- -----------------------------------------------------------------------------
INSERT INTO dbo.payment_methods (code, name) VALUES
 ('CASH', N'Nakit'), ('CARD', N'Kredi / banka kartı (demo)'), ('BANK_TRANSFER', N'Havale / EFT (demo)');

-- -----------------------------------------------------------------------------
-- 7) Olanaklar ve otellere dağılımı (çoktan çoğa: hotel_amenities ara tablosu).
--    icon_key frontend'deki ikon eşlemesine gider; veritabanına HTML/SVG yazılmaz.
-- -----------------------------------------------------------------------------
INSERT INTO dbo.amenities (code, name, icon_key) VALUES
 ('WIFI', N'Ücretsiz Wi-Fi', 'wifi'), ('BREAKFAST_AREA', N'Kahvaltı salonu', 'coffee'),
 ('PARKING', N'Otopark', 'car'), ('MEETING_ROOM', N'Toplantı salonu', 'presentation'),
 ('GYM', N'Spor salonu', 'dumbbell');

-- Her otelde olmayan olanaklar: Sivas ve Çankırı'da spor salonu, Çankırı'da toplantı salonu yok.
INSERT INTO dbo.hotel_amenities (hotel_id, amenity_id)
SELECT h.id, a.id
FROM dbo.hotels h
CROSS JOIN dbo.amenities a
WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK')
  AND NOT (a.code = 'GYM' AND h.code IN ('SIV', 'CNK'))
  AND NOT (a.code = 'MEETING_ROOM' AND h.code = 'CNK');

-- -----------------------------------------------------------------------------
-- 8) Personel. Genel yönetici (MANAGER) hiçbir otele bağlı değildir (hotel_id NULL)
--    ve tüm otelleri yönetir. Her otelde 2 resepsiyon, 3 kat görevlisi.
--    Kat görevlilerinin giriş hesabı yoktur; resepsiyon temizlik işlerini onlara atar.
-- -----------------------------------------------------------------------------
INSERT INTO dbo.staff (hotel_id, first_name, last_name, job_title, phone, hire_date)
VALUES (NULL, N'Selin', N'Yönetici', 'MANAGER', N'+90 500 000 00 00', '2024-09-01');

DECLARE @staff_seed TABLE (seq int, first_name nvarchar(80), last_name nvarchar(80), job_title varchar(20));
INSERT INTO @staff_seed VALUES
 (1, N'Deniz', N'Resepsiyon', 'RECEPTION'), (2, N'Ece', N'Resepsiyon', 'RECEPTION'),
 (3, N'Murat', N'Kat', 'HOUSEKEEPING'), (4, N'Zeynep', N'Kat', 'HOUSEKEEPING'), (5, N'Kemal', N'Kat', 'HOUSEKEEPING');

INSERT INTO dbo.staff (hotel_id, first_name, last_name, job_title, phone, hire_date)
SELECT h.id, s.first_name, s.last_name + N' ' + h.code, s.job_title,
       N'+90 500 000 ' + RIGHT('00' + CAST(h.id AS varchar(2)), 2) + N' ' + RIGHT('00' + CAST(s.seq AS varchar(2)), 2),
       '2025-01-01'
FROM dbo.hotels h
CROSS JOIN @staff_seed s
WHERE h.code IN ('IST', 'ANK', 'SIV', 'CNK');

COMMIT TRANSACTION;

-- PRINT içinde alt sorgu kullanılamaz (SQL Server kuralı); sayılar önce değişkene alınır.
DECLARE @season_count int = (SELECT COUNT(*) FROM dbo.season_prices);
DECLARE @staff_count int = (SELECT COUNT(*) FROM dbo.staff);
PRINT N'001_catalog: 4 otel, 12 oda tipi, 80 oda, ' + CAST(@season_count AS nvarchar(10)) +
      N' sezon fiyatı, 16 ek hizmet, ' + CAST(@staff_count AS nvarchar(10)) + N' personel yüklendi';
