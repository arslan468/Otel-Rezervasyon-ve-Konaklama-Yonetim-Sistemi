-- =============================================================================
-- Anadolu Hotels: TEK DOSYALIK KURULUM BETİĞİ (SQL Server 2022)
-- Bu dosya scripts/migrate.py bundle ile ÜRETİLİR; elle düzenlemeyin.
-- İçerik: database/bootstrap.sql + database/migrations/V*.sql + database/seed/*.sql
-- Çalıştırma (sqlcmd):  sqlcmd -S localhost -U sa -C -I -f 65001 -i anadolu_hotels_tam_kurulum.sql
-- SSMS'te: Query > SQLCMD Mode açık olmalı (aşağıdaki :setvar satırı için).
-- Boş bir sunucuda çalıştırılmalıdır; migration'lar zaten uygulanmışsa ilk INSERT
-- schema_migrations'ta birincil anahtar hatası verir (bu durumda migrate.py kullanın).
-- =============================================================================
:setvar DbName AnadoluHotels
SET QUOTED_IDENTIFIER ON;
GO

-- ----- database/bootstrap.sql -----
/*
================================================================================
  bootstrap.sql — VERİTABANINI VE MIGRATION GEÇMİŞİ TABLOSUNU HAZIRLAR
================================================================================
  NE YAPAR?
    1) AnadoluHotels veritabanı yoksa oluşturur (varsa DOKUNMAZ, asla silmez).
    2) Uyumluluk seviyesini 160'a (SQL Server 2022) ayarlar.
    3) dbo.schema_migrations tablosunu oluşturur: hangi V*.sql dosyasının uygulandığını tutar.

  NASIL ÇALIŞTIRILIR?
    Doğrudan değil, scripts/migrate.py bootstrap komutuyla. migrate.py bu dosyayı "master"
    veritabanına bağlanarak çalıştırır (çünkü hedef veritabanı henüz olmayabilir) ve
    $(DbName) yerine MSSQL_DB ortam değişkenindeki adı koyar (sqlcmd değişkeni).

  NEDEN Turkish_CI_AS?
    Collation (karşılaştırma kuralı) metinlerin nasıl sıralanıp karşılaştırılacağını belirler.
    Turkish: "ı/İ, ş, ğ" gibi harfler Türkçe alfabe sırasıyla sıralanır.
    CI (case-insensitive): "ayse@x.com" ile "AYSE@x.com" aynı kabul edilir -> e-posta
    benzersizliği büyük/küçük harf hilesiyle aşılamaz.
    AS (accent-sensitive): "ş" ile "s" farklıdır.

  NEDEN UYUMLULUK 160?
    GENERATE_SERIES (V001'de takvim üretimi) ve diğer SQL Server 2022 özellikleri bu
    seviyede çalışır. tests/00_smoke.sql bu ayarı doğrular.

  Tekrar çalıştırılabilir (idempotent): her adım "yoksa oluştur" mantığıyla yazıldı.
================================================================================
*/
SET NOCOUNT ON;  -- "1 row affected" mesajlarını kapatır, çıktı okunur kalsın

-- 1) Veritabanı: DB_ID adı verilen veritabanının kimliğini döndürür, yoksa NULL.
IF DB_ID(N'$(DbName)') IS NULL
BEGIN
    -- CREATE DATABASE doğrudan değişkenle yazılamadığı için dinamik SQL kullanılır.
    -- QUOTENAME adı köşeli paranteze alır; ad içinde özel karakter olsa bile güvenlidir.
    DECLARE @sql nvarchar(400) = N'CREATE DATABASE ' + QUOTENAME(N'$(DbName)') + N' COLLATE Turkish_CI_AS';
    EXEC (@sql);
    PRINT N'Veritabanı oluşturuldu: $(DbName)';
END
ELSE
    PRINT N'Veritabanı zaten var: $(DbName)';
GO

-- 2) Uyumluluk seviyesi: SQL Server 2022 = 160.
ALTER DATABASE [$(DbName)] SET COMPATIBILITY_LEVEL = 160;
GO

-- Sonraki komutlar hedef veritabanında çalışsın.
USE [$(DbName)];
GO

-- 3) Migration geçmişi tablosu. migrate.py her başarılı migration'dan sonra buraya
--    (aynı transaction içinde) bir satır ekler; "migrate" komutu bu listede olanları atlar.
IF OBJECT_ID(N'dbo.schema_migrations', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.schema_migrations (
        version    varchar(30)   NOT NULL CONSTRAINT PK_schema_migrations PRIMARY KEY, -- "V001"
        file_name  nvarchar(200) NOT NULL,                                             -- "V001__catalog.sql"
        applied_at datetime2(3)  NOT NULL CONSTRAINT DF_schema_migrations_applied_at DEFAULT SYSUTCDATETIME() -- uygulama anı (UTC)
    );
    PRINT N'schema_migrations oluşturuldu';
END
GO
GO

USE [$(DbName)];
GO

-- ----- database/migrations/V001__catalog.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V001__catalog.sql — KATALOG VE KİMLİK TABLOLARI
================================================================================
  NE YAPAR?
    Otelin "sabit" verisini tutan tabloları oluşturur: oteller, oda tipleri, odalar,
    sezon fiyatları, misafirler, personel, kullanıcı hesapları, ek hizmetler, ödeme
    yöntemleri, olanaklar ve gece takvimi. Bu veriler yavaş değişir ve çoğunu yönetici girer.

  HOCANIN PDF'İNDEKİ TABLOLARLA EŞLEME
    OdaTipi -> room_types,  Oda -> rooms,  SezonFiyati -> season_prices,  Misafir -> guests,
    Personel -> staff,  Kullanici -> users,  EkHizmet -> extra_services
  Ek tablolar ve gerekçeleri:
    hotels          : çoklu otel desteği (PDF ek puanı). Oda tipi, hizmet ve personel otele bağlı.
    amenities +
    hotel_amenities : otelin olanakları (Wi-Fi, otopark...). Çoktan çoğa ilişki ara tabloyla.
    payment_methods : ödeme türü (PDF: nakit, kart) metin olarak değil katalogdan seçilir;
                      yazım hatası ("Kart"/"kart"/"KART") imkansız olur.
    calendar_dates  : 2025–2031 arası her gün bir satır. Rezervasyonun geceleri bu takvimden
                      üretilir (4–5. gün) ve takvim dışı tarih FK ile engellenir.
    hotel_images bu sürümde yok (docs/decisions.md, 2026-12-07).

  ORTAK KURALLAR
    - Şema dbo, tablo adları çoğul snake_case, PK "id int IDENTITY(1,1)" (otomatik artan sayı).
    - Her kısıtın açık adı var: PK_ birincil anahtar, FK_ yabancı anahtar, UQ_ benzersiz,
      CK_ kontrol (CHECK), DF_ varsayılan değer, UX_ benzersiz indeks. Hata mesajında hangi
      kuralın çiğnendiği adından okunur.
    - FK'lerde ON DELETE yazılmadı = NO ACTION: bağlı kaydı olan satır silinemez. Sistem
      fiziksel silme yerine is_active = 0 (pasifleştirme) kullanır.
    - Para decimal(12,2): kuruş hassasiyeti kesin; float yuvarlama hatası yapar.
    - Zaman datetime2(3) ve UTC (SYSUTCDATETIME). Türkiye saatine view'larda çevrilir.
    - row_version rowversion: SQL Server her güncellemede otomatik değiştirir. İki yönetici
      aynı kaydı aynı anda düzenlerse ikincisinin eski veriyi ezmesini engellemek için
      (iyimser eşzamanlılık / optimistic concurrency) kullanılır.

  BAĞLANTILAR
    - V002 işlem tabloları bu tablolara FK ile bağlanır.
    - seed/001_catalog.sql 4 oteli ve katalog verisini yükler; tests/01 ve tests/03 doğrular.
    - Backend 9. günde her tablo için bir Entity sınıfı (Hotel, RoomType, Room...) yazacak.
================================================================================
*/

-- ============================================================================
-- hotels — Otel
-- Zincirdeki her şube bir satır. code kısa ve okunur kimliktir (IST, ANK...) ve
-- arayüzde/raporlarda kullanılır. check_in/out_time otelin standart giriş-çıkış saati;
-- iptal politikası (girişe 24 saat) ve geç çıkış kuralı bu saatlere göre hesaplanır.
-- ============================================================================
CREATE TABLE dbo.hotels (
    id              int IDENTITY(1,1) NOT NULL CONSTRAINT PK_hotels PRIMARY KEY,
    code            varchar(10)    NOT NULL CONSTRAINT UQ_hotels_code UNIQUE,
    name            nvarchar(120)  NOT NULL,
    city            nvarchar(60)   NOT NULL,
    address         nvarchar(300)  NOT NULL,
    phone           nvarchar(25)   NOT NULL,
    contact_email   nvarchar(254)  NOT NULL,
    description     nvarchar(2000) NOT NULL,
    timezone        varchar(50)    NOT NULL CONSTRAINT DF_hotels_timezone DEFAULT 'Europe/Istanbul',
    check_in_time   time(0)        NOT NULL CONSTRAINT DF_hotels_check_in_time DEFAULT '14:00',
    check_out_time  time(0)        NOT NULL CONSTRAINT DF_hotels_check_out_time DEFAULT '12:00',
    is_active       bit            NOT NULL CONSTRAINT DF_hotels_is_active DEFAULT 1,
    created_at      datetime2(3)   NOT NULL CONSTRAINT DF_hotels_created_at DEFAULT SYSUTCDATETIME(),
    row_version     rowversion     NOT NULL,
    -- Kod büyük harf ve 2-10 karakter olmalı (ör. 'ist' yazılamaz).
    CONSTRAINT CK_hotels_code_format CHECK (code = UPPER(code) AND LEN(code) BETWEEN 2 AND 10)
);
GO

-- ============================================================================
-- amenities, hotel_amenities — Olanaklar (çoktan çoğa)
-- ============================================================================
CREATE TABLE dbo.amenities (
    id         int IDENTITY(1,1) NOT NULL CONSTRAINT PK_amenities PRIMARY KEY,
    code       varchar(30)  NOT NULL CONSTRAINT UQ_amenities_code UNIQUE,
    name       nvarchar(80) NOT NULL,
    icon_key   varchar(40)  NOT NULL,
    is_active  bit          NOT NULL CONSTRAINT DF_amenities_is_active DEFAULT 1
);
GO

CREATE TABLE dbo.hotel_amenities (
    hotel_id    int NOT NULL CONSTRAINT FK_hotel_amenities_hotel REFERENCES dbo.hotels(id),
    amenity_id  int NOT NULL CONSTRAINT FK_hotel_amenities_amenity REFERENCES dbo.amenities(id),
    CONSTRAINT PK_hotel_amenities PRIMARY KEY (hotel_id, amenity_id)
);
GO

-- ============================================================================
-- room_types — OdaTipi  (PDF: tip adı, kapasite, açıklama, temel fiyat)
-- Her otelin kendi oda tipleri vardır (İstanbul Standart ile Sivas Standart'ın fiyatı farklı).
-- base_price: sezon tanımlı olmayan gecelerde uygulanan gecelik fiyat.
-- ============================================================================
CREATE TABLE dbo.room_types (
    id           int IDENTITY(1,1) NOT NULL CONSTRAINT PK_room_types PRIMARY KEY,
    hotel_id     int            NOT NULL CONSTRAINT FK_room_types_hotel REFERENCES dbo.hotels(id),
    code         varchar(20)    NOT NULL,
    name         nvarchar(80)   NOT NULL,
    capacity     tinyint        NOT NULL,
    description  nvarchar(1000) NOT NULL,
    base_price   decimal(12,2)  NOT NULL,
    is_active    bit            NOT NULL CONSTRAINT DF_room_types_is_active DEFAULT 1,
    created_at   datetime2(3)   NOT NULL CONSTRAINT DF_room_types_created_at DEFAULT SYSUTCDATETIME(),
    row_version  rowversion     NOT NULL,
    -- Bir otelde aynı tip iki kez tanımlanamaz.
    CONSTRAINT UQ_room_types_hotel_code UNIQUE (hotel_id, code),
    CONSTRAINT CK_room_types_code CHECK (code IN ('STANDARD', 'DELUXE', 'SUITE')),
    -- Kapasite 1-10 kişi; rezervasyondaki kişi sayısı bunu aşamaz (5. gün prosedürü).
    CONSTRAINT CK_room_types_capacity CHECK (capacity BETWEEN 1 AND 10),
    CONSTRAINT CK_room_types_base_price CHECK (base_price > 0)
);
GO

-- ============================================================================
-- rooms — Oda
-- hotel_id saklanmaz; room_type üzerinden türetilir (3NF). Otel içinde oda numarası
-- benzersizliği 4. günde tr_rooms_validate trigger'ı ile sağlanacak.
-- ============================================================================
CREATE TABLE dbo.rooms (
    id            int IDENTITY(1,1) NOT NULL CONSTRAINT PK_rooms PRIMARY KEY,
    room_type_id  int          NOT NULL CONSTRAINT FK_rooms_room_type REFERENCES dbo.room_types(id),
    room_number   varchar(10)  NOT NULL,
    floor_number  smallint     NOT NULL,
    opened_on     date         NOT NULL,
    status        varchar(20)  NOT NULL CONSTRAINT DF_rooms_status DEFAULT 'AVAILABLE',
    is_active     bit          NOT NULL CONSTRAINT DF_rooms_is_active DEFAULT 1,
    created_at    datetime2(3) NOT NULL CONSTRAINT DF_rooms_created_at DEFAULT SYSUTCDATETIME(),
    row_version   rowversion   NOT NULL,
    CONSTRAINT UQ_rooms_type_number UNIQUE (room_type_id, room_number),
    -- PDF: boş (AVAILABLE), dolu (OCCUPIED), temizlikte (CLEANING), bakımda (MAINTENANCE).
    -- Bu sütunu uygulama değil trigger'lar değiştirir: check-in -> OCCUPIED, check-out -> CLEANING (7. gün).
    CONSTRAINT CK_rooms_status CHECK (status IN ('AVAILABLE', 'OCCUPIED', 'CLEANING', 'MAINTENANCE')),
    CONSTRAINT CK_rooms_floor CHECK (floor_number BETWEEN -5 AND 100)
);
GO

-- ============================================================================
-- season_prices — SezonFiyati; aralık [start_date, end_date)
-- Aynı oda tipinde aktif sezon çakışması 4. günde tr_season_prices_validate ile engellenecek.
-- ============================================================================
CREATE TABLE dbo.season_prices (
    id             int IDENTITY(1,1) NOT NULL CONSTRAINT PK_season_prices PRIMARY KEY,
    room_type_id   int           NOT NULL CONSTRAINT FK_season_prices_room_type REFERENCES dbo.room_types(id),
    name           nvarchar(80)  NOT NULL,
    start_date     date          NOT NULL,
    end_date       date          NOT NULL,
    nightly_price  decimal(12,2) NOT NULL,
    is_active      bit           NOT NULL CONSTRAINT DF_season_prices_is_active DEFAULT 1,
    created_at     datetime2(3)  NOT NULL CONSTRAINT DF_season_prices_created_at DEFAULT SYSUTCDATETIME(),
    row_version    rowversion    NOT NULL,
    -- Başlangıç bitişten önce olmalı; bitiş günü sezona dahil değildir [start, end).
    CONSTRAINT CK_season_prices_dates CHECK (start_date < end_date),
    CONSTRAINT CK_season_prices_price CHECK (nightly_price > 0)
);
GO

-- ============================================================================
-- guests — Misafir  (PDF: ad, soyad, TC/pasaport no, telefon, e-posta, doğum tarihi)
-- TC kimlik no ve pasaport tek bir 'belge' yapısında tutulur: document_type + ülke + numara.
-- Numara metin (nvarchar) çünkü başında 0 olabilir ve pasaportta harf bulunur; sayı tipi
-- baştaki sıfırı silerdi.
-- e-posta burada benzersiz DEĞİL (aynı kişi farklı rezervasyonlarda aynı adresi kullanabilir);
-- giriş için benzersiz e-posta users tablosundadır.
-- (hiçbir otelin malı değildir; otele rezervasyonla bağlanır)
-- ============================================================================
CREATE TABLE dbo.guests (
    id                int IDENTITY(1,1) NOT NULL CONSTRAINT PK_guests PRIMARY KEY,
    first_name        nvarchar(80)  NOT NULL,
    last_name         nvarchar(80)  NOT NULL,
    document_type     varchar(15)   NOT NULL,
    document_country  char(2)       NOT NULL,
    document_number   nvarchar(30)  NOT NULL,
    birth_date        date          NOT NULL,
    phone             nvarchar(25)  NULL,
    email             nvarchar(254) NULL,
    created_at        datetime2(3)  NOT NULL CONSTRAINT DF_guests_created_at DEFAULT SYSUTCDATETIME(),
    row_version       rowversion    NOT NULL,
    -- Aynı belge (tür + ülke + numara) iki misafire ait olamaz.
    CONSTRAINT UQ_guests_document UNIQUE (document_type, document_country, document_number),
    CONSTRAINT CK_guests_document_type CHECK (document_type IN ('NATIONAL_ID', 'PASSPORT')),
    CONSTRAINT CK_guests_document_country CHECK (document_country = UPPER(document_country)),
    CONSTRAINT CK_guests_birth_date CHECK (birth_date >= '1900-01-01')
);
GO

-- ============================================================================
-- staff — Personel  (PDF: ad, soyad, görev, işe giriş tarihi)
-- Görevler: RECEPTION (resepsiyon), HOUSEKEEPING (kat görevlisi), MANAGER (yönetici).
-- yalnızca global MANAGER'da hotel_id NULL olabilir
-- ============================================================================
CREATE TABLE dbo.staff (
    id           int IDENTITY(1,1) NOT NULL CONSTRAINT PK_staff PRIMARY KEY,
    hotel_id     int          NULL CONSTRAINT FK_staff_hotel REFERENCES dbo.hotels(id),
    first_name   nvarchar(80) NOT NULL,
    last_name    nvarchar(80) NOT NULL,
    job_title    varchar(20)  NOT NULL,
    phone        nvarchar(25) NULL,
    hire_date    date         NOT NULL,
    is_active    bit          NOT NULL CONSTRAINT DF_staff_is_active DEFAULT 1,
    created_at   datetime2(3) NOT NULL CONSTRAINT DF_staff_created_at DEFAULT SYSUTCDATETIME(),
    row_version  rowversion   NOT NULL,
    CONSTRAINT CK_staff_job_title CHECK (job_title IN ('RECEPTION', 'HOUSEKEEPING', 'MANAGER')),
    -- Resepsiyon ve kat görevlisi mutlaka bir otelde çalışır; yalnızca genel yönetici otelsiz olabilir.
    CONSTRAINT CK_staff_hotel_required CHECK (job_title = 'MANAGER' OR hotel_id IS NOT NULL)
);
GO

-- ============================================================================
-- users — Kullanici  (PDF: giriş bilgileri, rol, ilişkili misafir veya personel)
-- Şifre asla düz metin saklanmaz: password_hash BCrypt özetidir (backend 9. gün üretir).
-- GUEST yalnızca guest_id, RECEPTION/ADMIN yalnızca staff_id taşır
-- E-posta uygulamada trim + küçük harf yapılır; benzersizlik bu biçimde.
-- ============================================================================
CREATE TABLE dbo.users (
    id             int IDENTITY(1,1) NOT NULL CONSTRAINT PK_users PRIMARY KEY,
    email          nvarchar(254) NOT NULL CONSTRAINT UQ_users_email UNIQUE,
    password_hash  varchar(255)  NOT NULL,
    role           varchar(20)   NOT NULL,
    guest_id       int           NULL CONSTRAINT FK_users_guest REFERENCES dbo.guests(id),
    staff_id       int           NULL CONSTRAINT FK_users_staff REFERENCES dbo.staff(id),
    is_active      bit           NOT NULL CONSTRAINT DF_users_is_active DEFAULT 1,
    created_at     datetime2(3)  NOT NULL CONSTRAINT DF_users_created_at DEFAULT SYSUTCDATETIME(),
    row_version    rowversion    NOT NULL,
    CONSTRAINT CK_users_role CHECK (role IN ('GUEST', 'RECEPTION', 'ADMIN')),
    -- Rol ile bağlantı tutarlı olmalı: GUEST yalnızca misafire, RECEPTION/ADMIN yalnızca
    -- personele bağlanır. Böylece misafir hesabı personel yetkisi alamaz (veritabanı garantisi).
    CONSTRAINT CK_users_role_link CHECK (
        (role = 'GUEST' AND guest_id IS NOT NULL AND staff_id IS NULL)
        OR (role IN ('RECEPTION', 'ADMIN') AND staff_id IS NOT NULL AND guest_id IS NULL)),
    CONSTRAINT CK_users_email_trimmed CHECK (email = LTRIM(RTRIM(email)) AND email LIKE '%_@_%')
);
GO
-- Filtered unique index: bir misafirin en fazla bir hesabı olur; NULL olan satırlar sayılmaz
-- (normal UNIQUE kısıtı birden fazla NULL'a izin vermezdi).
CREATE UNIQUE INDEX UX_users_guest ON dbo.users(guest_id) WHERE guest_id IS NOT NULL;
CREATE UNIQUE INDEX UX_users_staff ON dbo.users(staff_id) WHERE staff_id IS NOT NULL;
GO

-- ============================================================================
-- extra_services — EkHizmet  (PDF: hizmet adı, birim fiyat)
-- Otel bazlıdır: İstanbul'daki spa fiyatı Sivas'takinden farklı olabilir.
-- Konaklamada kullanılınca fiyat stay_services'e kopyalanır (V002).
-- ============================================================================
CREATE TABLE dbo.extra_services (
    id           int IDENTITY(1,1) NOT NULL CONSTRAINT PK_extra_services PRIMARY KEY,
    hotel_id     int           NOT NULL CONSTRAINT FK_extra_services_hotel REFERENCES dbo.hotels(id),
    code         varchar(30)   NOT NULL,
    name         nvarchar(80)  NOT NULL,
    unit_price   decimal(12,2) NOT NULL,
    is_active    bit           NOT NULL CONSTRAINT DF_extra_services_is_active DEFAULT 1,
    created_at   datetime2(3)  NOT NULL CONSTRAINT DF_extra_services_created_at DEFAULT SYSUTCDATETIME(),
    row_version  rowversion    NOT NULL,
    CONSTRAINT UQ_extra_services_hotel_code UNIQUE (hotel_id, code),
    CONSTRAINT CK_extra_services_price CHECK (unit_price > 0)
);
GO

-- ============================================================================
-- payment_methods — ödeme yöntemi kataloğu (nakit, kart, ...)
-- ============================================================================
CREATE TABLE dbo.payment_methods (
    id         int IDENTITY(1,1) NOT NULL CONSTRAINT PK_payment_methods PRIMARY KEY,
    code       varchar(30)  NOT NULL CONSTRAINT UQ_payment_methods_code UNIQUE,
    name       nvarchar(80) NOT NULL,
    is_active  bit          NOT NULL CONSTRAINT DF_payment_methods_is_active DEFAULT 1
);
GO

-- ============================================================================
-- calendar_dates — gece üretimi için takvim (2025-01-01 .. 2031-12-31)
-- GENERATE_SERIES(0, n) 0'dan n'e sayı üretir (SQL Server 2022 özelliği); her sayı
-- 1 Ocak 2025'e gün olarak eklenir. Sonuç: 2.556 günlük takvim.
-- ============================================================================
CREATE TABLE dbo.calendar_dates (
    calendar_date date NOT NULL CONSTRAINT PK_calendar_dates PRIMARY KEY
);
GO
INSERT INTO dbo.calendar_dates (calendar_date)
SELECT DATEADD(day, s.value, CAST('2025-01-01' AS date))
FROM GENERATE_SERIES(0, DATEDIFF(day, '2025-01-01', '2031-12-31')) AS s;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V001', N'V001__catalog.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V002__transactions.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V002__transactions.sql — İŞLEM (HAREKET) TABLOLARI
================================================================================
  NE YAPAR?
    Otelin günlük hareketlerini tutan tabloları oluşturur: rezervasyon, rezervasyonun
    geceleri ve kişileri, oda-gece kilitleri, konaklama, ek hizmet tüketimi, geç çıkış
    ücreti, ödeme işlemleri, ödemeler, temizlik kayıtları, işlem logu ve e-posta kuyruğu.

  NEDEN AYRI BİR MIGRATION?
    V001 "katalog" verisidir (otel, oda, fiyat, kişi): yavaş değişir, yönetici girer.
    V002 "hareket" verisidir: her rezervasyonda, her check-in/out'ta yeni satır oluşur.
    Bu ayrım hem dosyaları okunur kılar hem de ER diyagramında iki katmanı netleştirir.

  HOCANIN PDF'İNDEKİ TABLOLARLA EŞLEME
    Rezervasyon      -> reservations
    Konaklama        -> stays
    KonaklamaHizmeti -> stay_services
    Odeme            -> payments (+ payment_operations: hangi işlemin ödemesi olduğu)
    TemizlikKaydi    -> cleaning_tasks
    IslemLog         -> audit_logs   (4. günde trigger'lar dolduracak)
  PDF'te olmayan ama gerekenler (gerekçeleri aşağıda, her tablonun başında):
    reservation_nights, reservation_guests, room_night_locks, stay_adjustments, email_outbox

  BAĞLANTILAR
    - V001'deki rooms, guests, staff, users, extra_services, payment_methods,
      season_prices ve calendar_dates tablolarına FK ile bağlanır.
    - 4. gün: tr_reservations_inventory trigger'ı room_night_locks'u doldurur (çakışma engeli),
      tr_reservations_audit / tr_payments_audit audit_logs'a yazar.
    - 5. gün: usp_create_reservation_hold, usp_pay_reservation, usp_cancel_reservation bu tablolara yazar.
    - 7. gün: usp_check_in, usp_check_out (TRANSACTION + ROLLBACK) stays/payments/cleaning_tasks'a yazar.
    - Backend: Reservation, Stay, Payment... entity'leri (9. gün) bu sütunlarla birebir eşlenir.

  ORTAK KURALLAR (V001 ile aynı)
    - Tablo adları çoğul snake_case, PK "id int IDENTITY".
    - Her kısıtın açık bir adı var (PK_, FK_, UQ_, CK_, DF_, UX_). Hata mesajında hangi
      kuralın çiğnendiği okunur; raporda ve sunumda adıyla anlatılır.
    - FK'lerde ON DELETE belirtilmedi => NO ACTION. Finansal ve geçmiş kayıtlar asla
      zincirleme silinmez; silmek yerine durum değiştirilir (CANCELLED, VOID...).
    - Para: decimal(12,2). float kullanılmaz çünkü 0.1 + 0.2 gibi işlemlerde kuruş kaybeder.
    - Olay zamanları: datetime2(3) ve UTC (SYSUTCDATETIME). Türkiye saatine view'larda çevrilir.
    - Konaklama tarihleri: date. Aralık [giriş, çıkış) yani çıkış günü gece sayılmaz.

  migrate.py bu dosyanın tamamını tek transaction içinde çalıştırır: bir tablo bile
  hata verirse hiçbiri oluşmaz ve schema_migrations'a V002 yazılmaz.
================================================================================
*/

-- =============================================================================
-- 1) reservations — REZERVASYON  (PDF: Rezervasyon)
-- -----------------------------------------------------------------------------
-- Bir misafirin bir odayı belirli tarih aralığı için ayırmasıdır. Sistemin merkez tablosu.
-- Bir rezervasyonda tek oda vardır (sözleşme 2. bölüm: çok odalı rezervasyon yok).
--
-- Neden "total_price" sütunu YOK?
--   Toplam tutar reservation_nights satırlarının toplamıdır. Ayrıca saklarsak iki yerde
--   aynı bilgi olur ve biri güncellenip diğeri unutulursa tutarsızlık doğar (3NF ihlali,
--   türetilmiş veri). Toplamı 7. günün usp_calculate_stay_total prosedürü ve
--   vw_reservation_balance view'u hesaplar.
--
-- Neden hotel_id YOK?
--   Otel, oda -> oda tipi -> otel zincirinden bulunur. Burada tekrar saklamak geçişli
--   bağımlılık olur (3NF ihlali).
-- =============================================================================
CREATE TABLE dbo.reservations (
    -- Teknik birincil anahtar. API'de ve FK'lerde kullanılır.
    id                   int IDENTITY(1,1) NOT NULL CONSTRAINT PK_reservations PRIMARY KEY,

    -- Misafire gösterilen kod (ör. AH-7K2QX9). Sunucu üretir (5. gün, usp_create_reservation_hold).
    -- id'yi dışarı göstermek yerine tahmin edilmesi zor kod kullanılır: başka birinin
    -- rezervasyon numarasını sırayla deneyip görmeyi zorlaştırır.
    reservation_code     varchar(20)   NOT NULL CONSTRAINT UQ_reservations_code UNIQUE,

    -- Rezervasyonu yapan / sahibi olan misafir. Kullanıcı hesabı olmak zorunda değil:
    -- resepsiyon, hesabı olmayan bir misafir adına da rezervasyon açabilir.
    booker_guest_id      int           NOT NULL CONSTRAINT FK_reservations_booker_guest REFERENCES dbo.guests(id),

    -- Atanan fiziksel oda. Misafir oda TİPİ seçer, prosedür uygun en küçük numaralı odayı atar.
    room_id              int           NOT NULL CONSTRAINT FK_reservations_room REFERENCES dbo.rooms(id),

    -- Giriş ve çıkış günleri. [check_in_date, check_out_date) aralığı:
    -- 10 Aralık giriş, 12 Aralık çıkış = 10 ve 11 Aralık geceleri = 2 gece.
    -- Böylece bir misafirin çıkış günü, sonraki misafirin giriş günü olabilir.
    check_in_date        date          NOT NULL,
    check_out_date       date          NOT NULL,

    -- Odada kalacak toplam kişi. Oda tipinin kapasitesini aşamaz; bu kontrol tablolar arası
    -- olduğu için CHECK ile değil 5. gündeki prosedürde yapılır.
    party_size           tinyint       NOT NULL,

    -- Rezervasyon durumu. PDF'teki karşılıkları:
    --   PENDING = beklemede (30 dk ödeme süresi), CONFIRMED = onaylı, CANCELLED = iptal,
    --   COMPLETED = tamamlandı. Ek olarak: CHECKED_IN (misafir otelde), EXPIRED (30 dk
    --   içinde ödenmedi), NO_SHOW (misafir gelmedi).
    -- Durum geçişleri yalnızca prosedürlerle yapılır (sözleşme 5. bölüm, durum diyagramı).
    status               varchar(20)   NOT NULL CONSTRAINT DF_reservations_status DEFAULT 'PENDING',

    -- PENDING kaydın ödeme için son anı = created_at + 30 dakika.
    -- Onaydan sonra da silinmez; "ne zamana kadar beklenmişti" bilgisi tarihsel olarak kalır.
    hold_expires_at      datetime2(3)  NOT NULL,

    -- Onay ve iptal anları; ilgili durumlara geçildiğinde prosedür doldurur.
    confirmed_at         datetime2(3)  NULL,
    cancelled_at         datetime2(3)  NULL,
    cancellation_reason  nvarchar(300) NULL,

    -- Kaydı hangi kullanıcı oluşturdu (misafirin kendisi mi, resepsiyon mu). Denetim için.
    created_by_user_id   int           NOT NULL CONSTRAINT FK_reservations_created_by REFERENCES dbo.users(id),

    -- Oluşturulma anı (UTC). PDF: "oluşturma tarihi".
    created_at           datetime2(3)  NOT NULL CONSTRAINT DF_reservations_created_at DEFAULT SYSUTCDATETIME(),

    -- SQL Server'ın her güncellemede otomatik artırdığı sürüm damgası. İki kişi aynı
    -- kaydı aynı anda değiştirmeye çalışırsa ikincisini fark edip 409 vermek için kullanılır.
    row_version          rowversion    NOT NULL,

    -- Giriş günü çıkış gününden önce olmalı (en az 1 gece).
    CONSTRAINT CK_reservations_dates CHECK (check_in_date < check_out_date),
    -- En fazla 30 gece (sözleşme 4.1). Uzun konaklama ayrı iş kuralı gerektirir.
    CONSTRAINT CK_reservations_max_nights CHECK (DATEDIFF(day, check_in_date, check_out_date) <= 30),
    CONSTRAINT CK_reservations_party_size CHECK (party_size >= 1),
    CONSTRAINT CK_reservations_status CHECK (status IN
        ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED', 'CANCELLED', 'EXPIRED', 'NO_SHOW')),
    -- İptal edilmiş bir kaydın iptal zamanı mutlaka olmalı; tutarlılık veritabanında garanti.
    CONSTRAINT CK_reservations_cancelled_at CHECK (status <> 'CANCELLED' OR cancelled_at IS NOT NULL),
    -- Onaylı, otelde veya tamamlanmış kaydın onay zamanı olmalı (ödeme alınmadan onay yok).
    CONSTRAINT CK_reservations_confirmed_at CHECK (
        status NOT IN ('CONFIRMED', 'CHECKED_IN', 'COMPLETED') OR confirmed_at IS NOT NULL)
);
GO

-- =============================================================================
-- 2) reservation_guests — REZERVASYONDA KALACAK KİŞİLER
-- -----------------------------------------------------------------------------
-- Neden var? Bir odada birden fazla kişi kalabilir ve otel her konaklayanın kimliğini
-- kaydetmek zorundadır. "Rezervasyon N — N Misafir" ilişkisi çoktan çoğadır; çoktan çoğa
-- ilişki ilişkisel modelde ara tablo ile kurulur (1NF: bir sütuna kişi listesi yazılmaz).
-- Rezervasyon sahibi (booker) odada kalmıyorsa bu listede yer almayabilir.
-- =============================================================================
CREATE TABLE dbo.reservation_guests (
    reservation_id  int     NOT NULL CONSTRAINT FK_reservation_guests_reservation REFERENCES dbo.reservations(id),
    guest_id        int     NOT NULL CONSTRAINT FK_reservation_guests_guest REFERENCES dbo.guests(id),
    -- Listedeki sıra (1. kişi, 2. kişi...). Ekranda sabit sıra göstermek için.
    position        tinyint NOT NULL,
    -- Birleşik PK: aynı kişi aynı rezervasyona iki kez eklenemez.
    CONSTRAINT PK_reservation_guests PRIMARY KEY (reservation_id, guest_id),
    -- Aynı sıra numarası iki kişiye verilemez.
    CONSTRAINT UQ_reservation_guests_position UNIQUE (reservation_id, position),
    CONSTRAINT CK_reservation_guests_position CHECK (position >= 1)
);
GO

-- =============================================================================
-- 3) reservation_nights — REZERVASYONUN GECELERİ VE ANLAŞILAN FİYAT
-- -----------------------------------------------------------------------------
-- PDF: "toplam tutar, konaklanan her gece için o geceye ait sezon fiyatı toplanarak hesaplanır."
-- Bu tablo her gece için bir satır tutar ve o gecenin fiyatını REZERVASYON ANINDA kaydeder.
--
-- Neden fiyat kopyalanıyor, bu tekrar (denormalizasyon) değil mi?
--   Hayır. Burada saklanan "bugünkü katalog fiyatı" değil, "misafirle anlaşılan fiyat"tır;
--   ayrı bir olgudur. Yönetici yarın sezon fiyatını değiştirirse, ödemesi alınmış eski
--   rezervasyonun tutarı değişmemelidir. (Fatura mantığı / snapshot.) 3NF açısından
--   unit_price, (reservation_id, night_date) anahtarına doğrudan bağlıdır.
--
-- season_price_id: Fiyatın hangi sezondan geldiğini gösterir (NULL = sezon yok, oda tipinin
-- temel fiyatı kullanıldı). Sadece kaynağı izlemek içindir; fiyat tekrar oradan okunmaz.
-- =============================================================================
CREATE TABLE dbo.reservation_nights (
    reservation_id   int           NOT NULL CONSTRAINT FK_reservation_nights_reservation REFERENCES dbo.reservations(id),
    -- Gecenin tarihi. calendar_dates'e FK: takvim dışı (geçersiz) bir tarih yazılamaz.
    night_date       date          NOT NULL CONSTRAINT FK_reservation_nights_calendar REFERENCES dbo.calendar_dates(calendar_date),
    unit_price       decimal(12,2) NOT NULL,
    season_price_id  int           NULL CONSTRAINT FK_reservation_nights_season REFERENCES dbo.season_prices(id),
    -- Bir rezervasyonun aynı gecesi iki kez yazılamaz.
    CONSTRAINT PK_reservation_nights PRIMARY KEY (reservation_id, night_date),
    CONSTRAINT CK_reservation_nights_price CHECK (unit_price > 0)
);
GO

-- =============================================================================
-- 4) room_night_locks — ODA-GECE KİLİDİ (ÇİFT SATIŞI VERİTABANINDA İMKANSIZ KILAR)
-- -----------------------------------------------------------------------------
-- PDF'in "en önemli iş kuralı": aynı oda çakışan tarihlerde iki kez rezerve edilemez ve
-- bu kural veritabanı seviyesinde uygulanmalıdır.
--
-- Nasıl çalışır?
--   Aktif (PENDING/CONFIRMED/CHECKED_IN) her rezervasyonun her gecesi için buraya bir satır
--   yazılır: (oda, gece) -> rezervasyon. PRIMARY KEY (room_id, night_date) olduğu için
--   aynı odanın aynı gecesi İKİNCİ kez yazılamaz; SQL Server PK ihlaliyle reddeder.
--
-- Neden sadece trigger'da SELECT ile kontrol etmek yetmez?
--   İki istek aynı milisaniyede gelirse ikisi de "oda boş" görebilir (yarış durumu).
--   PK kısıtı ise veritabanı motorunun kendi kilidiyle korunur: aynı anda gelen iki
--   INSERT'ten yalnızca biri başarılı olur. Yani bu tablo eşzamanlılık güvencesidir.
--
-- Kim doldurur? 4. günde yazılacak tr_reservations_inventory trigger'ı. Rezervasyon
--   iptal/expire/no-show/tamamlandı olunca aynı trigger kilitleri siler ve oda tekrar satılır.
-- =============================================================================
CREATE TABLE dbo.room_night_locks (
    room_id         int  NOT NULL CONSTRAINT FK_room_night_locks_room REFERENCES dbo.rooms(id),
    -- calendar_dates'e FK: takvimde olmayan bir gece için kilit (dolayısıyla rezervasyon) oluşamaz.
    night_date      date NOT NULL CONSTRAINT FK_room_night_locks_calendar REFERENCES dbo.calendar_dates(calendar_date),
    reservation_id  int  NOT NULL CONSTRAINT FK_room_night_locks_reservation REFERENCES dbo.reservations(id),
    -- ÇİFT SATIŞ ENGELİNİN KALBİ: bir oda bir gece yalnızca bir rezervasyona ait olabilir.
    CONSTRAINT PK_room_night_locks PRIMARY KEY (room_id, night_date),
    -- Bir rezervasyonun aynı gecesi için iki kilit olamaz.
    CONSTRAINT UQ_room_night_locks_reservation_night UNIQUE (reservation_id, night_date)
);
GO

-- =============================================================================
-- 5) stays — KONAKLAMA  (PDF: Konaklama)
-- -----------------------------------------------------------------------------
-- Misafir gerçekten otele geldiğinde (check-in) oluşur. Rezervasyon "plan", konaklama
-- "gerçekleşen" kayıttır. PDF: "Rezervasyon, gerçek giriş–çıkış zamanı, işlemi yapan personel".
--
-- Ayrı "status" sütunu yok: actual_check_out_at NULL ise konaklama açıktır (misafir otelde).
-- Durumu ayrıca saklamak, aynı bilgiyi iki yerde tutmak olurdu.
--
-- Bağlantılar: check-in'de 7. günün tr_stays_room_status trigger'ı odayı OCCUPIED yapar;
-- check-out'ta (actual_check_out_at dolunca) odayı CLEANING yapar ve cleaning_tasks açar.
-- =============================================================================
CREATE TABLE dbo.stays (
    id                    int IDENTITY(1,1) NOT NULL CONSTRAINT PK_stays PRIMARY KEY,
    -- Her rezervasyonun en fazla bir konaklaması olur (UNIQUE). 1-1 ilişki.
    reservation_id        int          NOT NULL CONSTRAINT FK_stays_reservation REFERENCES dbo.reservations(id)
                                       CONSTRAINT UQ_stays_reservation UNIQUE,
    -- Gerçek giriş anı (UTC). Planlanan tarih reservations'ta, gerçekleşen burada.
    actual_check_in_at    datetime2(3) NOT NULL,
    -- Gerçek çıkış anı. NULL = misafir hâlâ otelde.
    actual_check_out_at   datetime2(3) NULL,
    -- Check-in'i yapan resepsiyon personeli (PDF: işlemi yapan personel).
    check_in_staff_id     int          NOT NULL CONSTRAINT FK_stays_check_in_staff REFERENCES dbo.staff(id),
    -- Check-out'u yapan personel.
    check_out_staff_id    int          NULL CONSTRAINT FK_stays_check_out_staff REFERENCES dbo.staff(id),
    created_at            datetime2(3) NOT NULL CONSTRAINT DF_stays_created_at DEFAULT SYSUTCDATETIME(),
    row_version           rowversion   NOT NULL,
    -- Çıkış, girişten önce olamaz.
    CONSTRAINT CK_stays_checkout_after_checkin CHECK (actual_check_out_at IS NULL OR actual_check_out_at >= actual_check_in_at),
    -- Çıkış zamanı ve çıkışı yapan personel birlikte dolu ya da birlikte boş olmalı:
    -- "kim çıkardı bilinmeyen çıkış" veya "çıkışı yapılmamış ama personeli yazılmış" kayıt olamaz.
    CONSTRAINT CK_stays_checkout_pair CHECK (
        (actual_check_out_at IS NULL AND check_out_staff_id IS NULL)
        OR (actual_check_out_at IS NOT NULL AND check_out_staff_id IS NOT NULL))
);
GO

-- =============================================================================
-- 6) stay_services — KONAKLAMA SIRASINDA ALINAN EK HİZMETLER  (PDF: KonaklamaHizmeti)
-- -----------------------------------------------------------------------------
-- PDF: "Konaklama, ek hizmet, adet, tarih". Resepsiyon kahvaltı, spa, otopark, oda servisi
-- gibi hizmetleri konaklama hesabına ekler; check-out'ta toplam tutara dahil edilir.
--
-- unit_price neden burada da var? Hizmetin katalog fiyatı (extra_services.unit_price)
-- sonradan değişebilir. Misafire o gün hangi fiyattan satıldıysa o fiyat korunmalı
-- (reservation_nights ile aynı "anlaşılan fiyat" mantığı).
--
-- Silme yok, VOID var: Yanlış eklenen hizmet silinmez, gerekçesiyle VOID yapılır.
-- Böylece "kim, ne zaman, neden iptal etti" izi kalır (mali denetim).
-- =============================================================================
CREATE TABLE dbo.stay_services (
    id                  int IDENTITY(1,1) NOT NULL CONSTRAINT PK_stay_services PRIMARY KEY,
    stay_id             int           NOT NULL CONSTRAINT FK_stay_services_stay REFERENCES dbo.stays(id),
    extra_service_id    int           NOT NULL CONSTRAINT FK_stay_services_extra_service REFERENCES dbo.extra_services(id),
    quantity            int           NOT NULL,
    unit_price          decimal(12,2) NOT NULL,
    -- Hizmetin verildiği an (PDF: tarih).
    served_at           datetime2(3)  NOT NULL CONSTRAINT DF_stay_services_served_at DEFAULT SYSUTCDATETIME(),
    added_by_staff_id   int           NOT NULL CONSTRAINT FK_stay_services_added_by REFERENCES dbo.staff(id),
    status              varchar(10)   NOT NULL CONSTRAINT DF_stay_services_status DEFAULT 'ACTIVE',
    void_reason         nvarchar(300) NULL,
    voided_by_staff_id  int           NULL CONSTRAINT FK_stay_services_voided_by REFERENCES dbo.staff(id),
    voided_at           datetime2(3)  NULL,
    row_version         rowversion    NOT NULL,
    CONSTRAINT CK_stay_services_quantity CHECK (quantity > 0),
    CONSTRAINT CK_stay_services_price CHECK (unit_price > 0),
    CONSTRAINT CK_stay_services_status CHECK (status IN ('ACTIVE', 'VOID')),
    -- VOID ise gerekçe, personel ve zaman ÜÇÜ birden dolu; ACTIVE ise üçü de boş olmalı.
    CONSTRAINT CK_stay_services_void_fields CHECK (
        (status = 'ACTIVE' AND void_reason IS NULL AND voided_by_staff_id IS NULL AND voided_at IS NULL)
        OR (status = 'VOID' AND void_reason IS NOT NULL AND voided_by_staff_id IS NOT NULL AND voided_at IS NOT NULL))
);
GO

-- =============================================================================
-- 7) stay_adjustments — KONAKLAMAYA EK ÜCRET (GEÇ ÇIKIŞ)
-- -----------------------------------------------------------------------------
-- Geç çıkış ücreti bir "hizmet" değildir (katalogda yok, fiyatı son gece fiyatı × 2 olarak
-- hesaplanır). Bu yüzden ayrı tabloda tutulur. UNIQUE(stay_id, code): aynı konaklamaya
-- geç çıkış ücreti iki kez eklenemez (resepsiyon butona iki kez bassa bile).
-- 7. gündeki usp_check_out, resepsiyon açıkça "geç çıkış" seçerse bu satırı yazar.
-- =============================================================================
CREATE TABLE dbo.stay_adjustments (
    id                   int IDENTITY(1,1) NOT NULL CONSTRAINT PK_stay_adjustments PRIMARY KEY,
    stay_id              int           NOT NULL CONSTRAINT FK_stay_adjustments_stay REFERENCES dbo.stays(id),
    code                 varchar(20)   NOT NULL,
    amount               decimal(12,2) NOT NULL,
    description          nvarchar(200) NOT NULL,
    created_by_staff_id  int           NOT NULL CONSTRAINT FK_stay_adjustments_created_by REFERENCES dbo.staff(id),
    created_at           datetime2(3)  NOT NULL CONSTRAINT DF_stay_adjustments_created_at DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_stay_adjustments_stay_code UNIQUE (stay_id, code),
    -- Şimdilik tek tür ek ücret var; yeni tür eklenirse bu liste genişletilir.
    CONSTRAINT CK_stay_adjustments_code CHECK (code IN ('LATE_CHECKOUT')),
    CONSTRAINT CK_stay_adjustments_amount CHECK (amount > 0)
);
GO

-- =============================================================================
-- 8) payment_operations — ÖDEME İŞLEMİ (bir ödemenin NEDEN alındığı)
-- -----------------------------------------------------------------------------
-- Bir rezervasyon için üç tür para hareketi olur:
--   ROOM_PAYMENT : rezervasyon onayı için oda bedeli (misafir otele gelmeden önce),
--   CHECKOUT     : çıkışta ek hizmet + geç çıkış bakiyesi,
--   CANCELLATION : iptalde iade.
-- Bir işlem birden fazla ödeme satırı içerebilir (ör. 2000 TL nakit + 1000 TL kart).
--
-- UNIQUE(reservation_id, operation_type) neden önemli?
--   "Öde" butonuna iki kez basılırsa ikinci ROOM_PAYMENT işlemi oluşamaz; çift tahsilat
--   ve çift iade veritabanında engellenir. (docs/decisions.md: idempotency anahtarı yerine
--   bu basit kural seçildi.)
-- =============================================================================
CREATE TABLE dbo.payment_operations (
    id              int IDENTITY(1,1) NOT NULL CONSTRAINT PK_payment_operations PRIMARY KEY,
    reservation_id  int          NOT NULL CONSTRAINT FK_payment_operations_reservation REFERENCES dbo.reservations(id),
    operation_type  varchar(20)  NOT NULL,
    created_at      datetime2(3) NOT NULL CONSTRAINT DF_payment_operations_created_at DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_payment_operations_reservation_type UNIQUE (reservation_id, operation_type),
    CONSTRAINT CK_payment_operations_type CHECK (operation_type IN ('ROOM_PAYMENT', 'CHECKOUT', 'CANCELLATION'))
);
GO

-- =============================================================================
-- 9) payments — ÖDEME  (PDF: Odeme — Konaklama, tutar, ödeme türü, tarih)
-- -----------------------------------------------------------------------------
-- Her satır tek bir para hareketidir: CHARGE (tahsilat) veya REFUND (iade).
-- Net tahsilat = CHARGE toplamı − REFUND toplamı. İade için eski satır değiştirilmez,
-- yeni REFUND satırı eklenir (muhasebede kayıt silinmez, ters kayıt atılır).
--
-- stay_id neden NULL olabilir? PDF ödemeyi konaklamaya bağlar. Ama oda bedeli, misafir
-- henüz gelmeden (konaklama yokken) alınır. Bu yüzden ön ödemede stay_id boş kalır;
-- 7. gündeki usp_check_in, konaklama oluşunca bu ödemeleri o konaklamaya bağlar.
-- Hiç gelmeyen/iptal eden misafirin ödemesi stay'siz kalır. Rezervasyon bilgisi
-- operation_id -> payment_operations.reservation_id üzerinden bulunur (tekrar saklanmaz).
--
-- is_demo = 1 zorunlu: Bu bir ders projesi, gerçek tahsilat yapılmaz. CHECK kısıtı
-- "gerçek ödeme" kaydı oluşmasını veritabanında imkansız kılar. Kart numarası tutulmaz.
-- =============================================================================
CREATE TABLE dbo.payments (
    id                    int IDENTITY(1,1) NOT NULL CONSTRAINT PK_payments PRIMARY KEY,
    operation_id          int           NOT NULL CONSTRAINT FK_payments_operation REFERENCES dbo.payment_operations(id),
    stay_id               int           NULL CONSTRAINT FK_payments_stay REFERENCES dbo.stays(id),
    -- Ödeme türü (PDF: nakit, kart). payment_methods kataloğundan gelir (V001).
    payment_method_id     int           NOT NULL CONSTRAINT FK_payments_method REFERENCES dbo.payment_methods(id),
    entry_type            varchar(10)   NOT NULL,
    amount                decimal(12,2) NOT NULL,
    -- REFUND ise hangi tahsilatın iadesi olduğu (kendi tablosuna FK, "self reference").
    original_payment_id   int           NULL CONSTRAINT FK_payments_original REFERENCES dbo.payments(id),
    -- Parayı alan personel (misafir web'den öderse NULL).
    received_by_staff_id  int           NULL CONSTRAINT FK_payments_received_by REFERENCES dbo.staff(id),
    created_at            datetime2(3)  NOT NULL CONSTRAINT DF_payments_created_at DEFAULT SYSUTCDATETIME(),
    is_demo               bit           NOT NULL CONSTRAINT DF_payments_is_demo DEFAULT 1,
    CONSTRAINT CK_payments_entry_type CHECK (entry_type IN ('CHARGE', 'REFUND')),
    -- Tutar her zaman pozitif; yönü entry_type belirler. Negatif tutar karışıklık yaratır.
    CONSTRAINT CK_payments_amount CHECK (amount > 0),
    -- REFUND ise asıl ödeme belli olmalı; CHARGE ise olmamalı.
    CONSTRAINT CK_payments_refund_link CHECK (
        (entry_type = 'CHARGE' AND original_payment_id IS NULL)
        OR (entry_type = 'REFUND' AND original_payment_id IS NOT NULL)),
    CONSTRAINT CK_payments_demo_only CHECK (is_demo = 1)
);
GO

-- =============================================================================
-- 10) cleaning_tasks — TEMİZLİK KAYDI  (PDF: TemizlikKaydi — Oda, personel, tarih, durum)
-- -----------------------------------------------------------------------------
-- Check-out olunca 7. günün trigger'ı odayı CLEANING yapar ve buraya PENDING bir iş açar.
-- Resepsiyon işi kat görevlisine atar; iş DONE olunca oda tekrar AVAILABLE olur
-- (tr_cleaning_tasks_room_status). "Son temizlik tarihi" view'u (8. gün) bu tablodan
-- MAX(completed_at) ile hesaplanır (PDF view 2).
-- =============================================================================
CREATE TABLE dbo.cleaning_tasks (
    id                   int IDENTITY(1,1) NOT NULL CONSTRAINT PK_cleaning_tasks PRIMARY KEY,
    room_id              int           NOT NULL CONSTRAINT FK_cleaning_tasks_room REFERENCES dbo.rooms(id),
    -- Atanan kat görevlisi (HOUSEKEEPING). İş açıldığında henüz atanmamış olabilir.
    assigned_staff_id    int           NULL CONSTRAINT FK_cleaning_tasks_assigned REFERENCES dbo.staff(id),
    -- İşi açan personel (check-out'u yapan resepsiyon).
    created_by_staff_id  int           NOT NULL CONSTRAINT FK_cleaning_tasks_created_by REFERENCES dbo.staff(id),
    status               varchar(15)   NOT NULL CONSTRAINT DF_cleaning_tasks_status DEFAULT 'PENDING',
    notes                nvarchar(300) NULL,
    created_at           datetime2(3)  NOT NULL CONSTRAINT DF_cleaning_tasks_created_at DEFAULT SYSUTCDATETIME(),
    started_at           datetime2(3)  NULL,
    completed_at         datetime2(3)  NULL,
    row_version          rowversion    NOT NULL,
    CONSTRAINT CK_cleaning_tasks_status CHECK (status IN ('PENDING', 'IN_PROGRESS', 'DONE')),
    -- Başlamış veya bitmiş bir işin mutlaka bir görevlisi olmalı.
    CONSTRAINT CK_cleaning_tasks_assigned CHECK (status = 'PENDING' OR assigned_staff_id IS NOT NULL),
    -- DONE ise bitiş zamanı dolu; değilse boş. Böylece "son temizlik" hesabı güvenilir.
    CONSTRAINT CK_cleaning_tasks_completed CHECK (
        (status = 'DONE' AND completed_at IS NOT NULL) OR (status <> 'DONE' AND completed_at IS NULL)),
    -- Zaman sırası: açılış <= başlama <= bitiş.
    CONSTRAINT CK_cleaning_tasks_order CHECK (
        (started_at IS NULL OR started_at >= created_at)
        AND (completed_at IS NULL OR completed_at >= COALESCE(started_at, created_at)))
);
GO
-- Bir odada aynı anda yalnızca BİR açık temizlik işi olabilir. "Filtered unique index":
-- sadece completed_at IS NULL olan (açık) satırlar arasında benzersizlik aranır;
-- bitmiş eski işler serbestçe birikebilir.
CREATE UNIQUE INDEX UX_cleaning_tasks_open_room ON dbo.cleaning_tasks(room_id) WHERE completed_at IS NULL;
GO

-- =============================================================================
-- 11) audit_logs — İŞLEM GEÇMİŞİ  (PDF: IslemLog)
-- -----------------------------------------------------------------------------
-- PDF: "Tetikleyiciler tarafından doldurulan işlem geçmişi (hangi tabloda ne zaman ne değişti)".
-- 4. günde tr_reservations_audit ve tr_payments_audit trigger'ları her INSERT/UPDATE/DELETE
-- için buraya bir satır yazar. Uygulama bu tabloya doğrudan yazmaz.
--
-- record_id neden FK değil? Log birçok tabloya (reservations, payments...) işaret eder;
-- tek bir FK tanımlanamaz. Ayrıca kayıt ileride silinse bile log kalmalıdır.
-- old_values / new_values: değişen alanların JSON hali. Parola, kimlik no, kart gibi
-- hassas veriler LOG'A YAZILMAZ (trigger yalnızca seçili teknik alanları yazar).
-- Başarısız (ROLLBACK olan) bir işlemin logu da geri alınır; log yalnızca gerçekleşen
-- değişiklikleri gösterir.
-- =============================================================================
CREATE TABLE dbo.audit_logs (
    id             int IDENTITY(1,1) NOT NULL CONSTRAINT PK_audit_logs PRIMARY KEY,
    table_name     varchar(50)   NOT NULL,
    record_id      int           NOT NULL,
    action         varchar(10)   NOT NULL,
    old_values     nvarchar(max) NULL,
    new_values     nvarchar(max) NULL,
    -- İşlemi yapan kullanıcı. Backend her çağrıdan önce SESSION_CONTEXT'e yazar (9. gün);
    -- seed/arka plan işlerinde NULL.
    actor_user_id  int           NULL CONSTRAINT FK_audit_logs_actor REFERENCES dbo.users(id),
    source         varchar(20)   NOT NULL CONSTRAINT DF_audit_logs_source DEFAULT 'DATABASE',
    occurred_at    datetime2(3)  NOT NULL CONSTRAINT DF_audit_logs_occurred_at DEFAULT SYSUTCDATETIME(),
    CONSTRAINT CK_audit_logs_action CHECK (action IN ('INSERT', 'UPDATE', 'DELETE')),
    CONSTRAINT CK_audit_logs_source CHECK (source IN ('API', 'JOB', 'SEED', 'DATABASE')),
    -- JSON alanları doluysa geçerli JSON olmalı (raporda JSON_VALUE ile okunabilsin).
    CONSTRAINT CK_audit_logs_old_json CHECK (old_values IS NULL OR ISJSON(old_values) = 1),
    CONSTRAINT CK_audit_logs_new_json CHECK (new_values IS NULL OR ISJSON(new_values) = 1)
);
GO

-- =============================================================================
-- 12) email_outbox — E-POSTA KUYRUĞU (PDF ek puan: rezervasyon onayında e-posta)
-- -----------------------------------------------------------------------------
-- Neden e-posta doğrudan gönderilmiyor da kuyruğa yazılıyor? ("Outbox" deseni)
--   Ödeme/onay bir veritabanı transaction'ıdır. E-posta sunucusu (Gmail) o an yanıt
--   vermezse rezervasyon onayı geri alınmamalıdır. Bu yüzden onay prosedürü, AYNI
--   transaction içinde buraya PENDING bir satır yazar. Ayrı bir arka plan işi (16. gün)
--   commit edilmiş satırları alıp gönderir; hata olursa 3 kez dener.
-- UNIQUE(reservation_id, event_type): aynı rezervasyon için onay e-postası bir kez kuyruğa girer.
-- =============================================================================
CREATE TABLE dbo.email_outbox (
    id               int IDENTITY(1,1) NOT NULL CONSTRAINT PK_email_outbox PRIMARY KEY,
    reservation_id   int           NOT NULL CONSTRAINT FK_email_outbox_reservation REFERENCES dbo.reservations(id),
    event_type       varchar(30)   NOT NULL,
    -- Onay anındaki adres (misafir sonra adresini değiştirse bile gönderim tutarlı olur).
    recipient_email  nvarchar(254) NOT NULL,
    status           varchar(15)   NOT NULL CONSTRAINT DF_email_outbox_status DEFAULT 'PENDING',
    attempts         tinyint       NOT NULL CONSTRAINT DF_email_outbox_attempts DEFAULT 0,
    next_attempt_at  datetime2(3)  NOT NULL CONSTRAINT DF_email_outbox_next_attempt DEFAULT SYSUTCDATETIME(),
    claimed_at       datetime2(3)  NULL,
    sent_at          datetime2(3)  NULL,
    -- Son hata mesajı (şifre veya kişisel veri içermeyecek şekilde kısaltılmış).
    last_error       nvarchar(500) NULL,
    created_at       datetime2(3)  NOT NULL CONSTRAINT DF_email_outbox_created_at DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_email_outbox_reservation_event UNIQUE (reservation_id, event_type),
    CONSTRAINT CK_email_outbox_event CHECK (event_type IN ('RESERVATION_CONFIRMED')),
    CONSTRAINT CK_email_outbox_status CHECK (status IN ('PENDING', 'PROCESSING', 'SENT', 'FAILED')),
    CONSTRAINT CK_email_outbox_attempts CHECK (attempts <= 3),
    CONSTRAINT CK_email_outbox_sent CHECK (status <> 'SENT' OR sent_at IS NOT NULL)
);
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V002', N'V002__transactions.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V003__reservation_inventory.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V003__reservation_inventory.sql — ÇAKIŞMA (ÇİFT SATIŞ) TRIGGER'I
================================================================================
  NE YAPAR?
    reservations tablosuna tek bir AFTER INSERT, UPDATE trigger'ı ekler:
    tr_reservations_inventory. Bu trigger rezervasyonun her gecesini room_night_locks
    tablosuna "kilit" olarak yazar, artık gerekmeyen kilitleri siler ve aynı odanın
    aynı gecesi başka bir rezervasyona aitse işlemi okunur bir hatayla reddeder:
        THROW 51001, 'Oda bu tarihlerde dolu'
  NEDEN TRIGGER (Java'da if ile kontrol etmek yetmez mi)?
    1) Veriye sadece backend yazmıyor: SSMS'ten elle INSERT, seed betiği, ileride
       stored procedure'ler... Kural veritabanında olursa HİÇBİR yol onu atlayamaz.
    2) Java'da "önce SELECT ile boş mu bak, sonra INSERT et" yapılırsa iki kullanıcı
       aynı milisaniyede bakıp ikisi de "boş" görebilir (yarış durumu / race condition).
       Trigger aynı transaction içinde çalışır ve son güvence olarak
       room_night_locks'un PRIMARY KEY'i (room_id, night_date) vardır: aynı oda-gece
       ikinci kez yazılamaz, eşzamanlı ikinci istek PK ihlaliyle geri alınır.
    3) Trigger'ın kendi kontrolü (51001) ise hatayı OKUNUR yapar: kullanıcı/hoca
       "Violation of PRIMARY KEY..." yerine "Oda bu tarihlerde dolu" görür.
  TARİH ARALIĞI KURALI: [check_in_date, check_out_date)
    Giriş günü dahil, çıkış günü hariç. 10–13 Aralık rezervasyonu 10, 11, 12 Aralık
    gecelerini kilitler; 13 Aralık'ta aynı odaya başka misafir girebilir (komşu
    rezervasyonlar çakışmaz). Geceler calendar_dates tablosundan üretilir (V001).
  HANGİ DURUMLAR ODAYI TUTAR?
    Aktif: PENDING (ödeme bekliyor), CONFIRMED, CHECKED_IN, COMPLETED (geçmiş kayıt).
    Serbest bırakan: CANCELLED, EXPIRED, NO_SHOW -> kilitleri silinir, oda yeniden satılır.
  HATA KODLARI (docs/project-contract.md bölüm 9; backend 5./11. günde 409/400'e eşler)
    51001 çakışma: oda bu tarihlerde dolu
    51003 geçersiz durum geçişi (ör. CANCELLED -> CONFIRMED)
    51010 veri doğrulama: değiştirilemez alan, takvim dışı tarih, check-in sonrası oda/tarih değişimi
  NEDEN DELETE OLAYI YOK?
    Rezervasyon silinmez, iptal edilir (CANCELLED). Ayrıca room_night_locks ve
    reservation_nights tablolarının FK'si kilidi olan rezervasyonun silinmesini zaten
    engeller (FK kontrolü AFTER trigger'dan önce çalışır).
  BAĞLANTILAR
    - Tablolar: reservations, room_night_locks (V002), calendar_dates (V001).
    - Test: database/tests/04_reservation_overlap.sql (çakışma, komşu tarih, iptal, tarih değişimi).
    - 5. gün: usp_create_reservation_hold bu trigger'a güvenir; kendi içinde ayrıca kilit almaz.
    - 4. gün Efe: tr_reservations_audit (V004) aynı tabloya ayrı bir AFTER trigger'dır;
      görevler karışmasın diye çakışma ve log iki ayrı trigger'da tutuldu.
================================================================================
*/

CREATE TRIGGER dbo.tr_reservations_inventory
ON dbo.reservations
AFTER INSERT, UPDATE
AS
BEGIN
    -- "N rows affected" mesajları kapatılır; trigger'ın ürettiği bu mesajlar bazı
    -- istemcileri (JDBC) şaşırtabilir.
    SET NOCOUNT ON;

    -- UPDATE ... WHERE hiçbir satırı tutmadıysa da trigger bir kez çalışır.
    -- inserted boşsa yapacak iş yok.
    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- ÖNEMLİ: Trigger satır başına değil, KOMUT başına bir kez çalışır. Tek bir INSERT
    -- 10 rezervasyon ekleyebilir. Bu yüzden aşağıdaki her adım "SELECT @id = id FROM inserted"
    -- gibi tek satır varsayan kod yerine inserted/deleted üzerinden KÜME (set-based) çalışır.
    --   inserted: komuttan SONRAKİ satır değerleri (INSERT ve UPDATE'te dolu)
    --   deleted : komuttan ÖNCEKİ satır değerleri (yalnızca UPDATE'te dolu)

    ---------------------------------------------------------------------------
    -- 1) Değiştirilemez alanlar
    --    Rezervasyon kodu misafire verilen numaradır; rezervasyonu yapan misafir ve
    --    oluşturan kullanıcı ise geçmişin parçasıdır. Bunlar değişirse audit kaydı ve
    --    e-posta bilgisi anlamını yitirir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE i.reservation_code   <> d.reservation_code
           OR i.booker_guest_id    <> d.booker_guest_id
           OR i.created_by_user_id <> d.created_by_user_id)
        THROW 51010, N'Rezervasyon kodu, rezervasyonu yapan misafir ve oluşturan kullanıcı değiştirilemez.', 1;

    ---------------------------------------------------------------------------
    -- 2) Durum makinesi (state machine)
    --    Yeni rezervasyon her zaman PENDING doğar (ödeme bekler). Sonra yalnızca şu
    --    geçişlere izin verilir:
    --      PENDING    -> CONFIRMED (ödendi) | CANCELLED (iptal) | EXPIRED (süre doldu)
    --      CONFIRMED  -> CHECKED_IN (otele geldi) | CANCELLED | NO_SHOW (gelmedi)
    --      CHECKED_IN -> COMPLETED (check-out yapıldı)
    --    CANCELLED / EXPIRED / NO_SHOW / COMPLETED son durumlardır, geri dönülemez.
    --    Neden? Örneğin iptal edilip parası iade edilmiş bir rezervasyon tekrar
    --    CONFIRMED yapılırsa oda, ödeme ve kilit verisi birbiriyle çelişir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        LEFT JOIN deleted AS d ON d.id = i.id
        WHERE d.id IS NULL AND i.status <> 'PENDING')   -- d.id NULL => bu satır INSERT edildi
        THROW 51003, N'Yeni rezervasyon PENDING durumunda oluşturulmalıdır.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE i.status <> d.status
          AND NOT EXISTS (
              -- İzin verilen geçişlerin listesi; VALUES ile sanal bir tablo kurulur.
              SELECT 1
              FROM (VALUES ('PENDING',    'CONFIRMED'),
                           ('PENDING',    'CANCELLED'),
                           ('PENDING',    'EXPIRED'),
                           ('CONFIRMED',  'CHECKED_IN'),
                           ('CONFIRMED',  'CANCELLED'),
                           ('CONFIRMED',  'NO_SHOW'),
                           ('CHECKED_IN', 'COMPLETED')) AS t(from_status, to_status)
              WHERE t.from_status = d.status AND t.to_status = i.status))
        THROW 51003, N'Geçersiz rezervasyon durum geçişi.', 1;

    ---------------------------------------------------------------------------
    -- 3) Oda ve tarih yalnızca misafir gelmeden önce (PENDING / CONFIRMED) değişebilir.
    --    Check-in yapıldıktan sonra oda/tarih değişirse stays, ödeme ve temizlik
    --    kayıtları yanlış odayı gösterir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE (i.room_id <> d.room_id
               OR i.check_in_date  <> d.check_in_date
               OR i.check_out_date <> d.check_out_date)
          AND d.status NOT IN ('PENDING', 'CONFIRMED'))
        THROW 51010, N'Check-in yapılmış veya kapanmış rezervasyonun oda ve tarihleri değiştirilemez.', 1;

    ---------------------------------------------------------------------------
    -- 4) Takvim kontrolü
    --    Geceler calendar_dates'ten üretilir (2025-01-01 .. 2031-12-31). Takvimde
    --    olmayan bir gece varsa JOIN o geceyi sessizce düşürür ve rezervasyon EKSİK
    --    kilitlenirdi. Bunu önlemek için takvimden bulunan gece sayısı, iki tarih
    --    arasındaki gün farkına (DATEDIFF) eşit olmalı.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
          AND (SELECT COUNT(*)
               FROM dbo.calendar_dates AS c
               WHERE c.calendar_date >= i.check_in_date
                 AND c.calendar_date <  i.check_out_date)
              <> DATEDIFF(day, i.check_in_date, i.check_out_date))
        THROW 51010, N'Rezervasyon tarihleri takvim aralığının (2025-2031) dışında.', 1;

    ---------------------------------------------------------------------------
    -- 5) Artık gerekmeyen kilitleri serbest bırak
    --    a) Rezervasyon CANCELLED / EXPIRED / NO_SHOW olduysa: tüm geceleri boşalır,
    --       oda o tarihler için tekrar satılabilir.
    --    b) Oda değiştiyse: eski odadaki kilitler silinir (yenisi 7. adımda yazılır).
    --    c) Tarih kısaldı/kaydıysa: yeni aralığın dışında kalan geceler silinir.
    ---------------------------------------------------------------------------
    DELETE l
    FROM dbo.room_night_locks AS l
    JOIN inserted AS i ON i.id = l.reservation_id
    WHERE i.status NOT IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
       OR l.room_id    <> i.room_id
       OR l.night_date <  i.check_in_date
       OR l.night_date >= i.check_out_date;

    ---------------------------------------------------------------------------
    -- 6) ÇAKIŞMA KONTROLÜ (bu trigger'ın asıl görevi)
    --    Aktif her rezervasyonun her gecesi için: aynı odanın aynı gecesinde BAŞKA bir
    --    rezervasyonun kilidi var mı? Varsa 51001.
    --    WITH (UPDLOCK, HOLDLOCK): okunan kilit aralığı transaction bitene kadar
    --    kilitli tutulur (SERIALIZABLE davranış). Böylece kontrol ile 7. adımdaki INSERT
    --    arasında başka bir oturum araya giremez. Yine de bir yarış olursa PK son
    --    güvencedir: ikinci INSERT "PRIMARY KEY violation" ile reddedilir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.calendar_dates AS c
             ON  c.calendar_date >= i.check_in_date
             AND c.calendar_date <  i.check_out_date
        JOIN dbo.room_night_locks AS l WITH (UPDLOCK, HOLDLOCK)
             ON  l.room_id        = i.room_id
             AND l.night_date     = c.calendar_date
             AND l.reservation_id <> i.id          -- kendi kilidi çakışma sayılmaz
        WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED'))
        THROW 51001, N'Oda bu tarihlerde dolu', 1;

    -- Aynı komutla birden fazla rezervasyon eklendiyse, bunlar BİRBİRİYLE de
    -- çakışabilir (henüz hiçbirinin kilidi yok). Aynı oda-gece birden fazla satırda
    -- geçiyorsa yine 51001.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.calendar_dates AS c
             ON  c.calendar_date >= i.check_in_date
             AND c.calendar_date <  i.check_out_date
        WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
        GROUP BY i.room_id, c.calendar_date
        HAVING COUNT(*) > 1)
        THROW 51001, N'Oda bu tarihlerde dolu', 1;

    ---------------------------------------------------------------------------
    -- 7) Eksik kilitleri yaz
    --    Yeni rezervasyonun tüm geceleri; tarih uzadıysa/kaydıysa yeni geceler;
    --    oda değiştiyse yeni odanın geceleri. Zaten var olan kilit tekrar yazılmaz
    --    (NOT EXISTS), böylece durum değişikliği (PENDING -> CONFIRMED) gibi tarih/oda
    --    değiştirmeyen UPDATE'ler kilitlere dokunmaz.
    ---------------------------------------------------------------------------
    INSERT INTO dbo.room_night_locks (room_id, night_date, reservation_id)
    SELECT i.room_id, c.calendar_date, i.id
    FROM inserted AS i
    JOIN dbo.calendar_dates AS c
         ON  c.calendar_date >= i.check_in_date
         AND c.calendar_date <  i.check_out_date
    WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
      AND NOT EXISTS (
          SELECT 1
          FROM dbo.room_night_locks AS l
          WHERE l.reservation_id = i.id
            AND l.night_date     = c.calendar_date);
END;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V003', N'V003__reservation_inventory.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V004__audit_and_validation.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V004__audit_and_validation.sql — İŞLEM LOGU (IslemLog) VE DOĞRULAMA TRIGGER'LARI
================================================================================
  NE YAPAR? 5 trigger ekler:
    1) tr_reservations_audit     : reservations'taki her INSERT/UPDATE/DELETE'i audit_logs'a yazar.
    2) tr_payments_audit         : payments'taki her INSERT/UPDATE/DELETE'i audit_logs'a yazar.
    3) tr_payments_validate      : ödeme-konaklama eşleşmesi, iade kuralları, ödemenin değiştirilemezliği.
    4) tr_rooms_validate         : otel içinde oda numarası tekrarı ve rezervasyonu olan odanın değişmezliği.
    5) tr_season_prices_validate : aynı oda tipinde aktif sezon tarihlerinin çakışmaması.
  HOCANIN PDF'İ İLE BAĞLANTI
    PDF "IslemLog" tablosu ve "rezervasyon/ödeme işlemleri loglanmalı" şartı:
    audit_logs tablosu (V002) + bu dosyadaki iki audit trigger'ı.
  NEDEN LOG TRIGGER İLE (Java'da log yazmak yetmez mi)?
    Java yalnızca kendi yaptığı değişikliği loglar. Biri SSMS'ten elle UPDATE yaparsa
    Java'nın haberi olmaz. Trigger, değişiklik HANGİ yoldan gelirse gelsin çalışır.
    Ayrıca log, değişiklikle AYNI transaction'dadır: işlem geri alınırsa (ROLLBACK)
    logu da geri alınır; "olmamış bir değişikliğin logu" kalmaz.
  KİM YAPTI? (actor_user_id ve source)
    Trigger, değişikliği yapan uygulama kullanıcısını bilemez (veritabanına hep otel_app
    kullanıcısıyla bağlanılır). Bu yüzden backend her işlemden önce
        EXEC sp_set_session_context N'actor_user_id', <kullanıcı id>;
        EXEC sp_set_session_context N'source', 'API';
    çağıracak (9.–11. gün, ProcedureExecutor). Trigger bu değerleri SESSION_CONTEXT ile okur.
    Değer yoksa actor NULL, source 'DATABASE' olur (ör. SSMS'ten elle değişiklik).
  NE LOGLANIR, NE LOGLANMAZ?
    Rezervasyon: durum, oda, tarihler, kişi sayısı. Ödeme: işlem, tür, tutar, yöntem, konaklama.
    Kimlik belgesi, parola, e-posta, telefon gibi kişisel veriler log'a KOPYALANMAZ (KVKK).
    Değerler JSON metni olarak saklanır (FOR JSON PATH); CK_audit_logs_*_json kısıtı
    geçerli JSON olduğunu garanti eder.
  HATA KODLARI (docs/project-contract.md bölüm 9)
    51004 tutar: iade asıl ödemeyi aşıyor / iade CHARGE olmayan ya da başka rezervasyonun ödemesine bağlı
    51006 sezon: aynı oda tipinde aktif sezonlar kesişiyor
    51010 veri doğrulama: oda no tekrarı, kullanılan odanın değişimi, ödeme değişimi, yanlış konaklama
  BAĞLANTILAR
    - Tablolar: audit_logs, reservations, payments, payment_operations, stays (V002); rooms,
      room_types, season_prices (V001).
    - V003 tr_reservations_inventory ile aynı tabloda ayrı trigger: biri envanter, biri log.
    - Test: database/tests/05_audit_and_validation.sql.
    - Backend: işlem geçmişi ekranı ve /api/v1/audit-logs (12. gün) bu tabloyu okur.
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) tr_reservations_audit — rezervasyon değişikliklerinin logu
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_reservations_audit
ON dbo.reservations
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Hiç satır etkilenmediyse log yazma (ör. WHERE hiçbir satırı tutmayan UPDATE).
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    -- Değişikliği kim, hangi kanaldan yaptı? Backend bunları oturuma (session) yazar.
    -- TRY_CONVERT: değer yoksa veya dönüştürülemiyorsa hata vermek yerine NULL döner.
    DECLARE @actor  int         = TRY_CONVERT(int, SESSION_CONTEXT(N'actor_user_id'));
    DECLARE @source varchar(20) = TRY_CONVERT(varchar(20), SESSION_CONTEXT(N'source'));
    -- Bilinmeyen bir kaynak adı gelirse CHECK kısıtına takılıp asıl işlemi bozmasın:
    IF @source IS NULL OR @source NOT IN ('API', 'JOB', 'SEED', 'DATABASE')
        SET @source = 'DATABASE';

    -- inserted ile deleted'ı FULL OUTER JOIN ile birleştirerek işlem türü bulunur:
    --   ikisinde de var -> UPDATE, sadece inserted'ta -> INSERT, sadece deleted'ta -> DELETE.
    -- Tek INSERT ile 5 rezervasyon eklendiyse 5 log satırı yazılır (set-based).
    INSERT INTO dbo.audit_logs (table_name, record_id, action, old_values, new_values, actor_user_id, source)
    SELECT
        'reservations',
        COALESCE(i.id, d.id),
        CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'UPDATE'
             WHEN i.id IS NOT NULL THEN 'INSERT'
             ELSE 'DELETE' END,
        -- Eski değerler: sadece UPDATE/DELETE'te var. FOR JSON PATH satırı JSON nesnesine çevirir,
        -- WITHOUT_ARRAY_WRAPPER köşeli parantezi kaldırır, INCLUDE_NULL_VALUES NULL alanları da yazar.
        -- "WHERE d.id IS NOT NULL": INSERT'te deleted tarafı boştur; alt sorgu satır döndürmez
        -- ve sonuç NULL olur (içi null dolu bir JSON yerine hiç değer yazılmaz).
        (SELECT d.status, d.room_id, d.check_in_date, d.check_out_date, d.party_size
             WHERE d.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        -- Yeni değerler: sadece INSERT/UPDATE'te var.
        (SELECT i.status, i.room_id, i.check_in_date, i.check_out_date, i.party_size
             WHERE i.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        @actor,
        @source
    FROM inserted AS i
    FULL OUTER JOIN deleted AS d ON d.id = i.id;
END;
GO

-------------------------------------------------------------------------------
-- 2) tr_payments_audit — ödeme hareketlerinin logu
--    Aynı kalıp; loglanan alanlar ödemeye özgü. Ödemeler normalde değiştirilmez
--    (bkz. tr_payments_validate), tek izinli UPDATE stay_id'nin bağlanmasıdır; o da loglanır.
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_payments_audit
ON dbo.payments
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    DECLARE @actor  int         = TRY_CONVERT(int, SESSION_CONTEXT(N'actor_user_id'));
    DECLARE @source varchar(20) = TRY_CONVERT(varchar(20), SESSION_CONTEXT(N'source'));
    IF @source IS NULL OR @source NOT IN ('API', 'JOB', 'SEED', 'DATABASE')
        SET @source = 'DATABASE';

    INSERT INTO dbo.audit_logs (table_name, record_id, action, old_values, new_values, actor_user_id, source)
    SELECT
        'payments',
        COALESCE(i.id, d.id),
        CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'UPDATE'
             WHEN i.id IS NOT NULL THEN 'INSERT'
             ELSE 'DELETE' END,
        (SELECT d.operation_id, d.entry_type, d.amount, d.payment_method_id, d.stay_id, d.original_payment_id
             WHERE d.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        (SELECT i.operation_id, i.entry_type, i.amount, i.payment_method_id, i.stay_id, i.original_payment_id
             WHERE i.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        @actor,
        @source
    FROM inserted AS i
    FULL OUTER JOIN deleted AS d ON d.id = i.id;
END;
GO

-------------------------------------------------------------------------------
-- 3) tr_payments_validate — ödeme kuralları
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_payments_validate
ON dbo.payments
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- a) Ödeme kaydı değiştirilemez (muhasebe kuralı: yanlış ödeme silinmez/düzeltilmez,
    --    iade satırıyla dengelenir). TEK istisna: check-in'de ön ödemenin konaklamaya
    --    bağlanması, yani stay_id'nin NULL'dan bir değere geçmesi (docs/project-contract.md, payments bölümü).
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE i.operation_id      <> d.operation_id
           OR i.entry_type        <> d.entry_type
           OR i.amount            <> d.amount
           OR i.payment_method_id <> d.payment_method_id
           -- original_payment_id NULL olabilir; NULL karşılaştırması için ISNULL(..., 0)
           OR ISNULL(i.original_payment_id, 0) <> ISNULL(d.original_payment_id, 0)
           -- stay_id bir kez dolduysa artık değişemez/boşaltılamaz
           OR (d.stay_id IS NOT NULL AND (i.stay_id IS NULL OR i.stay_id <> d.stay_id)))
        THROW 51010, N'Ödeme kaydı değiştirilemez; düzeltme iade satırıyla yapılır.', 1;

    -- b) Ödeme bağlandığı konaklama, ödemenin rezervasyonuna ait olmalı.
    --    payments'ta reservation_id yok (3NF): rezervasyon payment_operations üzerinden bulunur.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.payment_operations AS po ON po.id = i.operation_id
        JOIN dbo.stays              AS s  ON s.id  = i.stay_id
        WHERE s.reservation_id <> po.reservation_id)
        THROW 51010, N'Ödeme başka bir rezervasyonun konaklamasına bağlanamaz.', 1;

    -- c) İade (REFUND) yalnızca AYNI rezervasyonun bir CHARGE satırına bağlanabilir.
    --    İadenin iadesi ya da başka misafirin ödemesinden iade yapılamaz.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.payment_operations AS po  ON po.id  = i.operation_id
        JOIN dbo.payments           AS o   ON o.id   = i.original_payment_id
        JOIN dbo.payment_operations AS opo ON opo.id = o.operation_id
        WHERE i.entry_type = 'REFUND'
          AND (o.entry_type <> 'CHARGE' OR opo.reservation_id <> po.reservation_id))
        THROW 51004, N'İade yalnızca aynı rezervasyonun bir tahsilatına bağlanabilir.', 1;

    -- d) Bir tahsilata yapılan iadelerin TOPLAMI tahsilat tutarını aşamaz.
    --    Toplam, tablodaki tüm iadelerden hesaplanır (AFTER trigger olduğu için yeni
    --    satırlar da tabloda); böylece iki ayrı küçük iadeyle sınırı aşmak da engellenir.
    IF EXISTS (
        SELECT 1
        FROM dbo.payments AS o
        WHERE o.id IN (SELECT i.original_payment_id FROM inserted AS i WHERE i.original_payment_id IS NOT NULL)
          AND o.amount < (SELECT SUM(r.amount)
                          FROM dbo.payments AS r
                          WHERE r.original_payment_id = o.id AND r.entry_type = 'REFUND'))
        THROW 51004, N'İade toplamı asıl ödeme tutarını aşamaz.', 1;
END;
GO

-------------------------------------------------------------------------------
-- 4) tr_rooms_validate — oda kuralları
--    rooms tablosunda hotel_id yok (3NF: otel oda tipinden bulunur). Bu yüzden
--    "aynı otelde aynı oda numarası olmasın" kuralı UNIQUE kısıtıyla yazılamaz
--    (UQ_rooms_type_number sadece aynı oda TİPİ içinde korur); trigger ile korunur.
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_rooms_validate
ON dbo.rooms
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- İlgili otellerin satırları UPDLOCK, HOLDLOCK ile kilitlenir. Böylece iki oturum aynı
    -- anda aynı otele "305" numaralı oda eklemeye çalışırsa ikincisi birincinin
    -- transaction'ı bitene kadar bekler ve aşağıdaki kontrol onun eklediği odayı görür.
    -- (Değişkene atama sadece kilidi almak için; değeri kullanılmıyor.)
    DECLARE @locked int;
    SELECT @locked = COUNT(*)
    FROM dbo.hotels AS h WITH (UPDLOCK, HOLDLOCK)
    WHERE h.id IN (SELECT rt.hotel_id FROM inserted AS i JOIN dbo.room_types AS rt ON rt.id = i.room_type_id);

    -- a) Aynı otelde (farklı tipte bile olsa) aynı numaralı ikinci oda olamaz.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.room_types AS rt  ON rt.id = i.room_type_id
        JOIN dbo.room_types AS rt2 ON rt2.hotel_id = rt.hotel_id        -- aynı otelin tüm tipleri
        JOIN dbo.rooms      AS r2  ON r2.room_type_id = rt2.id
                                  AND r2.room_number  = i.room_number
                                  AND r2.id          <> i.id)          -- kendisi hariç
        THROW 51010, N'Bu otelde aynı numaralı bir oda zaten var.', 1;

    -- b) Rezervasyonu olan odanın tipi ve numarası değiştirilemez. Değişirse eski
    --    rezervasyonlar ve fiyatlar başka tipte bir odayı göstermeye başlar.
    --    (Durum, kat, aktiflik gibi alanlar değişebilir.)
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE (i.room_type_id <> d.room_type_id OR i.room_number <> d.room_number)
          AND EXISTS (SELECT 1 FROM dbo.reservations AS r WHERE r.room_id = i.id))
        THROW 51010, N'Rezervasyonu olan odanın tipi veya numarası değiştirilemez.', 1;
END;
GO

-------------------------------------------------------------------------------
-- 5) tr_season_prices_validate — sezon çakışması
--    Aynı oda tipinde iki AKTİF sezon aynı geceyi kapsarsa o gecenin fiyatı belirsiz
--    olur (hangisi geçerli?). Aralıklar [start_date, end_date) yani bitiş günü hariç;
--    iki aralık kesişir <=> a.start < b.end VE b.start < a.end.
--    Pasif (is_active = 0) sezonlar kontrol dışıdır: eski bir sezon pasif yapılıp aynı
--    tarihlere yeni fiyat girilebilir.
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_season_prices_validate
ON dbo.season_prices
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- Parent oda tipi satırlarını kilitle: aynı tipe aynı anda sezon ekleyen iki oturum sıraya girer.
    DECLARE @locked int;
    SELECT @locked = COUNT(*)
    FROM dbo.room_types AS rt WITH (UPDLOCK, HOLDLOCK)
    WHERE rt.id IN (SELECT i.room_type_id FROM inserted AS i);

    -- AFTER trigger'da tablo yeni satırları da içerir; bu yüzden aynı INSERT ile eklenen
    -- iki sezon birbiriyle de karşılaştırılmış olur.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.season_prices AS s
             ON  s.room_type_id = i.room_type_id
             AND s.id          <> i.id
             AND s.is_active    = 1
             AND s.start_date   < i.end_date
             AND i.start_date   < s.end_date
        WHERE i.is_active = 1)
        THROW 51006, N'Bu oda tipinde aynı tarihleri kapsayan aktif bir sezon zaten var.', 1;
END;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V004', N'V004__audit_and_validation.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V005__availability_and_hold.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V005__availability_and_hold.sql — BOŞ ODA ARAMA VE REZERVASYON OLUŞTURMA
================================================================================
  NE YAPAR?
    1) seq_reservation_code       : misafire verilen rezervasyon numarası için sayaç (SEQUENCE).
    2) fn_istanbul_now            : sunucunun "şu an"ını İstanbul saatine çevirir (UTC+3).
    3) fn_actor_can_act           : işlemi yapan kullanıcı bu otel / bu misafir adına işlem yapabilir mi?
    4) fn_night_prices            : bir oda tipinin [giriş, çıkış) aralığındaki her gecesinin fiyatı.
    5) usp_find_available_rooms   : verilen tarihlerde boş odaları ve toplam oda tutarını listeler.
    6) usp_create_reservation_hold: oda tipine göre boş odayı seçer, PENDING rezervasyon ve gece
                                    fiyatlarını TEK transaction'da yazar; 30 dakikalık ödeme süresi başlar.
  NEDEN STORED PROCEDURE?
    Hocanın şartı (en az 3 procedure) + iş kuralı veritabanında kalsın diye. Backend (11. gün)
    sadece "EXEC usp_create_reservation_hold ..." çağırır; aynı kural SSMS'ten de aynı çalışır.
    Procedure tek bir ağ çağrısında kilit + kontrol + INSERT yapar, Java'dan çok sayıda
    küçük sorgu göndermekten hem hızlı hem güvenlidir.
  FİYAT KURALI (docs/project-contract.md bölüm 4.3)
    Her gece için: o gece aktif bir sezon varsa sezonun gecelik fiyatı, yoksa oda tipinin
    temel fiyatı. Sezon aralığı [start_date, end_date). Fiyat kişi sayısından bağımsızdır.
    Rezervasyon anındaki fiyat reservation_nights'a "fotoğraf" (snapshot) olarak yazılır:
    yönetici sonradan fiyatı değiştirse de bu rezervasyonun tutarı değişmez.
  ZAMAN
    Olay zamanları UTC (SYSUTCDATETIME). "Bugün" ise otelin yerel tarihidir: Türkiye 2016'dan
    beri yaz saati uygulamıyor, sabit UTC+3. Bu yüzden basit DATEADD(hour, 3, ...) yeterli.
  HATA KODLARI: 51001 boş oda yok / kilit alınamadı, 51005 kapasite, 51007 yetki, 51010 veri.
  BAĞLANTILAR
    - V003 tr_reservations_inventory: INSERT sonrası geceleri room_night_locks'a O yazar;
      bu procedure kilit tablosuna kendisi yazmaz (tek sorumluluk).
    - V004 tr_reservations_audit: INSERT'i audit_logs'a yazar.
    - V006 (Efe): ödeme, iptal, süre dolumu, no-show bu rezervasyonları ilerletir.
    - Test: database/tests/06_availability_and_pricing.sql.
    - Backend 11. gün: GET /api/v1/availability ve POST /api/v1/reservations.
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) Rezervasyon numarası sayacı
--    IDENTITY değeri INSERT'ten SONRA belli olur; numarayı INSERT içinde üretmek için
--    bağımsız bir SEQUENCE kullanılır. Örnek numara: AH261210-00042.
--    CACHE 50: sayılar bellekte 50'şer ayrılır (hızlı); sunucu çökerse birkaç numara atlanabilir,
--    bu kabul edilebilir çünkü numara sadece benzersiz olmalı, ardışık olması gerekmez.
-------------------------------------------------------------------------------
CREATE SEQUENCE dbo.seq_reservation_code AS int START WITH 1 INCREMENT BY 1 CACHE 50;
GO

-------------------------------------------------------------------------------
-- 2) fn_istanbul_now — İstanbul yerel saati
--    Tek yerde tanımlandı ki "bugün" hesabı her procedure'de aynı olsun.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_istanbul_now()
RETURNS datetime2(3)
AS
BEGIN
    RETURN DATEADD(hour, 3, SYSUTCDATETIME());
END;
GO

-------------------------------------------------------------------------------
-- 3) fn_actor_can_act — yetki kontrolü
--    Kurallar (docs/project-contract.md "Yetki ve actor"):
--      - Kullanıcı aktif olmalı.
--      - GUEST: yalnızca kendi misafir kaydı (users.guest_id) adına işlem yapar.
--      - RECEPTION: yalnızca kendi otelindeki (staff.hotel_id) rezervasyonlarda.
--      - ADMIN: personel kaydı aktifse tüm otellerde.
--    1 = izinli, 0 = değil. Procedure'ler 0 gelirse THROW 51007 atar.
--    NEDEN fonksiyon? Aynı kontrol V005 ve V006'daki tüm procedure'lerde gerekiyor;
--    tek yerde yazılınca bir kural değişikliği her yere aynı anda yansır.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_actor_can_act(@ActorUserId int, @HotelId int, @GuestId int)
RETURNS bit
AS
BEGIN
    DECLARE @ok bit = 0;
    SELECT @ok = CASE
                   WHEN u.role = 'GUEST'     AND u.guest_id = @GuestId                      THEN 1
                   WHEN u.role = 'RECEPTION' AND s.is_active = 1 AND s.hotel_id = @HotelId  THEN 1
                   WHEN u.role = 'ADMIN'     AND s.is_active = 1                            THEN 1
                   ELSE 0 END
    FROM dbo.users AS u
    LEFT JOIN dbo.staff AS s ON s.id = u.staff_id     -- misafir hesabında staff yok, LEFT JOIN
    WHERE u.id = @ActorUserId AND u.is_active = 1;
    RETURN @ok;   -- kullanıcı yoksa SELECT satır döndürmez, @ok başlangıç değeri 0 kalır
END;
GO

-------------------------------------------------------------------------------
-- 4) fn_night_prices — gece gece fiyat (satır içi tablo fonksiyonu, inline TVF)
--    Inline TVF, sorguya "makro" gibi açılır; SQL Server bunu çağıran sorguyla birlikte
--    optimize eder (scalar fonksiyondan çok daha hızlı). Hem arama hem hold bunu kullanır,
--    böylece "aramada görülen fiyat" ile "rezervasyona yazılan fiyat" aynı formülden gelir.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_night_prices(@RoomTypeId int, @CheckInDate date, @CheckOutDate date)
RETURNS TABLE
AS
RETURN
    SELECT
        c.calendar_date                          AS night_date,
        COALESCE(s.nightly_price, rt.base_price) AS unit_price,      -- sezon yoksa temel fiyat
        s.id                                     AS season_price_id  -- hangi sezondan geldiği (yoksa NULL)
    FROM dbo.calendar_dates AS c
    JOIN dbo.room_types     AS rt ON rt.id = @RoomTypeId
    -- OUTER APPLY: her gece için o geceyi kapsayan aktif sezonu arar; bulamazsa NULL döner
    -- (LEFT JOIN benzeri). V004 tr_season_prices_validate aktif sezonların çakışmasını
    -- engellediği için en fazla bir sezon bulunur; TOP 1 + ORDER BY sadece güvence.
    OUTER APPLY (
        SELECT TOP 1 sp.id, sp.nightly_price
        FROM dbo.season_prices AS sp
        WHERE sp.room_type_id = rt.id
          AND sp.is_active    = 1
          AND sp.start_date  <= c.calendar_date
          AND c.calendar_date < sp.end_date
        ORDER BY sp.id) AS s
    WHERE c.calendar_date >= @CheckInDate
      AND c.calendar_date <  @CheckOutDate;   -- [giriş, çıkış): çıkış günü gece sayılmaz
GO

-------------------------------------------------------------------------------
-- 5) usp_find_available_rooms — boş oda arama
--    Girdi: otel, (isteğe bağlı) oda tipi, tarihler, kişi sayısı.
--    Çıktı: her uygun fiziksel oda için room_id, room_type_id, room_type_code,
--           room_number, nights, total_room_amount.
--    Bir oda UYGUN sayılır eğer:
--      - oda ve oda tipi aktif, oda bakımda (MAINTENANCE) değil,
--      - oda tipinin kapasitesi kişi sayısına yetiyor,
--      - aralıktaki hiçbir gece "engelleyen" bir kilit yok.
--    Engelleyen kilit: süresi DOLMAMIŞ PENDING, CONFIRMED, CHECKED_IN rezervasyonların kilidi.
--    Süresi dolmuş ama iş (job) henüz EXPIRED yapmamış PENDING engel sayılmaz
--    (uygulama kapalıyken bile arama doğru sonuç versin diye).
--    Bu procedure sadece OKUR, hiçbir şey yazmaz; bu yüzden transaction açmaz.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_find_available_rooms
    @HotelId      int,
    @RoomTypeId   int = NULL,      -- NULL: otelin tüm oda tipleri
    @CheckInDate  date,
    @CheckOutDate date,
    @PartySize    tinyint
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @nowUtc datetime2(3) = SYSUTCDATETIME();
    DECLARE @today  date         = CAST(dbo.fn_istanbul_now() AS date);

    -- Girdi doğrulama: geçersiz aramada boş liste yerine açık hata (frontend mesaj gösterir).
    IF @CheckInDate IS NULL OR @CheckOutDate IS NULL OR @CheckInDate >= @CheckOutDate
        THROW 51010, N'Çıkış tarihi giriş tarihinden sonra olmalıdır.', 1;
    IF @CheckInDate < @today
        THROW 51010, N'Geçmiş bir tarih için arama yapılamaz.', 1;
    IF DATEDIFF(day, @CheckInDate, @CheckOutDate) > 30
        THROW 51010, N'En fazla 30 gecelik rezervasyon yapılabilir.', 1;
    IF @PartySize IS NULL OR @PartySize < 1
        THROW 51005, N'Kişi sayısı en az 1 olmalıdır.', 1;

    SELECT
        r.id         AS room_id,
        rt.id        AS room_type_id,
        rt.code      AS room_type_code,
        r.room_number,
        DATEDIFF(day, @CheckInDate, @CheckOutDate) AS nights,
        -- Toplam tutar, aynı fiyat fonksiyonundan gece gece toplanır (CROSS APPLY her oda için çalışır).
        p.total_room_amount
    FROM dbo.rooms      AS r
    JOIN dbo.room_types AS rt ON rt.id = r.room_type_id
    JOIN dbo.hotels     AS h  ON h.id  = rt.hotel_id
    CROSS APPLY (
        SELECT SUM(np.unit_price) AS total_room_amount
        FROM dbo.fn_night_prices(rt.id, @CheckInDate, @CheckOutDate) AS np) AS p
    WHERE h.id = @HotelId
      AND h.is_active  = 1
      AND rt.is_active = 1
      AND r.is_active  = 1
      AND r.status    <> 'MAINTENANCE'
      AND rt.capacity >= @PartySize
      AND (@RoomTypeId IS NULL OR rt.id = @RoomTypeId)
      AND NOT EXISTS (
          SELECT 1
          FROM dbo.room_night_locks AS l
          JOIN dbo.reservations     AS res ON res.id = l.reservation_id
          WHERE l.room_id     = r.id
            AND l.night_date >= @CheckInDate
            AND l.night_date <  @CheckOutDate
            -- süresi dolmuş PENDING engel değil:
            AND NOT (res.status = 'PENDING' AND res.hold_expires_at <= @nowUtc))
    -- Deterministik sıra: önce oda tipi, sonra en küçük oda numarası.
    ORDER BY rt.id, r.room_number;
END;
GO

-------------------------------------------------------------------------------
-- 6) usp_create_reservation_hold — rezervasyon oluşturma (30 dakikalık blokaj)
--    Adımlar (hepsi TEK transaction; biri hata verirse hiçbiri kalmaz):
--      a) yetki, misafir, oda tipi, kapasite ve tarih kontrolleri
--      b) sp_getapplock ile "bu oda tipi" için uygulama kilidi (aynı tipe aynı anda iki
--         rezervasyon girişimi sıraya girer; son odayı iki kişi birden alamaz)
--      c) bu tipteki süresi dolmuş PENDING'leri EXPIRED yap (trigger kilitlerini boşaltır)
--      d) en küçük numaralı boş odayı seç
--      e) PENDING rezervasyonu INSERT et (V003 trigger'ı geceleri kilitler)
--      f) gece fiyatlarını reservation_nights'a yaz (snapshot)
--    Çıktı: OUTPUT parametreleri (testler ve Java için) + tek satırlık sonuç kümesi (API için).
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_create_reservation_hold
    @ActorUserId       int,
    @BookerGuestId     int,
    @RoomTypeId        int,
    @CheckInDate       date,
    @CheckOutDate      date,
    @PartySize         tinyint,
    @ReservationId     int            = NULL OUTPUT,
    @ReservationCode   varchar(20)    = NULL OUTPUT,
    @TotalRoomAmount   decimal(12,2)  = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    -- XACT_ABORT ON: herhangi bir çalışma zamanı hatasında transaction otomatik geri alınır;
    -- "yarısı yazılmış rezervasyon" (kilit var, fiyat yok gibi) asla kalmaz.
    SET XACT_ABORT ON;

    DECLARE @nowUtc  datetime2(3) = SYSUTCDATETIME();
    DECLARE @today   date         = CAST(dbo.fn_istanbul_now() AS date);
    DECLARE @hotelId int, @capacity tinyint, @roomId int, @lockResult int;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- a) Oda tipi ve oteli (aktif olmalı)
        SELECT @hotelId = rt.hotel_id, @capacity = rt.capacity
        FROM dbo.room_types AS rt
        JOIN dbo.hotels     AS h ON h.id = rt.hotel_id
        WHERE rt.id = @RoomTypeId AND rt.is_active = 1 AND h.is_active = 1;
        IF @hotelId IS NULL
            THROW 51010, N'Oda tipi bulunamadı veya satışa kapalı.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.guests WHERE id = @BookerGuestId)
            THROW 51010, N'Rezervasyonu yapan misafir bulunamadı.', 1;

        -- Yetki: misafir sadece kendi adına, resepsiyon sadece kendi otelinde.
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, @BookerGuestId) = 0
            THROW 51007, N'Bu işlem için yetkiniz yok.', 1;

        IF @PartySize IS NULL OR @PartySize < 1 OR @PartySize > @capacity
            THROW 51005, N'Kişi sayısı oda tipinin kapasitesini aşıyor.', 1;

        IF @CheckInDate IS NULL OR @CheckOutDate IS NULL OR @CheckInDate >= @CheckOutDate
            THROW 51010, N'Çıkış tarihi giriş tarihinden sonra olmalıdır.', 1;
        IF @CheckInDate < @today
            THROW 51010, N'Geçmiş bir tarih için rezervasyon yapılamaz.', 1;
        IF DATEDIFF(day, @CheckInDate, @CheckOutDate) > 30
            THROW 51010, N'En fazla 30 gecelik rezervasyon yapılabilir.', 1;

        -- b) Uygulama kilidi: "inventory:roomtype:<id>" adlı mantıksal kaynak.
        --    Exclusive + Transaction: transaction bitene kadar aynı tipe başka hold giremez.
        --    5 saniyede alınamazsa (<0) beklemeyi bırak ve meşgul hatası ver.
        DECLARE @resource nvarchar(255) = CONCAT(N'inventory:roomtype:', @RoomTypeId);
        EXEC @lockResult = sp_getapplock @Resource = @resource, @LockMode = 'Exclusive',
                                         @LockOwner = 'Transaction', @LockTimeout = 5000;
        IF @lockResult < 0
            THROW 51001, N'Oda tahsisi şu an meşgul, lütfen tekrar deneyin.', 1;

        -- c) Bu tipteki süresi dolmuş PENDING'leri kapat. Durum EXPIRED olunca V003 trigger'ı
        --    kilitlerini siler; yoksa d) adımında bu oda yanlışlıkla dolu görünürdü.
        UPDATE res
        SET status = 'EXPIRED'
        FROM dbo.reservations AS res
        JOIN dbo.rooms        AS r ON r.id = res.room_id
        WHERE r.room_type_id     = @RoomTypeId
          AND res.status         = 'PENDING'
          AND res.hold_expires_at <= @nowUtc;

        -- d) En küçük numaralı boş oda (docs: "uygun en küçük oda numarası deterministik").
        --    UPDLOCK, HOLDLOCK: seçilen odanın kilit aralığı transaction sonuna kadar tutulur.
        SELECT TOP 1 @roomId = r.id
        FROM dbo.rooms AS r
        WHERE r.room_type_id = @RoomTypeId
          AND r.is_active    = 1
          AND r.status      <> 'MAINTENANCE'
          AND NOT EXISTS (
              SELECT 1
              FROM dbo.room_night_locks AS l WITH (UPDLOCK, HOLDLOCK)
              WHERE l.room_id     = r.id
                AND l.night_date >= @CheckInDate
                AND l.night_date <  @CheckOutDate)
        ORDER BY r.room_number;

        IF @roomId IS NULL
            THROW 51001, N'Seçilen tarihlerde bu oda tipinde boş oda yok.', 1;

        -- e) Rezervasyon. Numara: AH + İstanbul tarihi (yyMMdd) + 5 haneli sayaç.
        --    NEXT VALUE FOR önce ayrı bir değişkene alınır (bazı ifadelerin içinde kullanılamaz).
        DECLARE @seq int = NEXT VALUE FOR dbo.seq_reservation_code;
        SET @ReservationCode = CONCAT('AH', FORMAT(@today, 'yyMMdd'), '-', RIGHT(CONCAT('00000', @seq), 5));

        INSERT INTO dbo.reservations (reservation_code, booker_guest_id, room_id, check_in_date,
                                      check_out_date, party_size, hold_expires_at, created_by_user_id)
        VALUES (@ReservationCode, @BookerGuestId, @roomId, @CheckInDate, @CheckOutDate, @PartySize,
                DATEADD(minute, 30, @nowUtc),   -- 30 dakikalık ödeme süresi
                @ActorUserId);
        SET @ReservationId = SCOPE_IDENTITY();  -- SCOPE_IDENTITY: trigger'ların ürettiği id'leri değil, bu INSERT'in id'sini verir

        -- f) Gece fiyatı snapshot'ı
        INSERT INTO dbo.reservation_nights (reservation_id, night_date, unit_price, season_price_id)
        SELECT @ReservationId, np.night_date, np.unit_price, np.season_price_id
        FROM dbo.fn_night_prices(@RoomTypeId, @CheckInDate, @CheckOutDate) AS np;

        SELECT @TotalRoomAmount = SUM(unit_price)
        FROM dbo.reservation_nights
        WHERE reservation_id = @ReservationId;

        COMMIT TRANSACTION;

        -- API'nin okuyacağı sonuç (oda numarası misafire gösterilmez, sadece id).
        SELECT @ReservationId AS reservation_id, @ReservationCode AS reservation_code,
               DATEADD(minute, 30, @nowUtc) AS hold_expires_at, @TotalRoomAmount AS total_room_amount;
    END TRY
    BEGIN CATCH
        -- Hata olduysa açık transaction'ı geri al ve hatayı numarasıyla birlikte yukarı ilet
        -- (THROW parametresiz = aynı hatayı yeniden fırlat). Java bunu numarasına göre 409/400 yapar.
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V005', N'V005__availability_and_hold.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V006__payment_cancel_expire.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V006__payment_cancel_expire.sql — ÖDEME, İPTAL, SÜRE DOLUMU VE GELMEDİ (NO-SHOW)
================================================================================
  NE YAPAR? Rezervasyonu yaşam döngüsünde ilerleten 4 stored procedure:
    1) usp_pay_reservation      : PENDING -> CONFIRMED. Demo ödemeyi (tek veya bölünmüş) kaydeder,
                                  onay e-postasını kuyruğa (email_outbox) yazar.
    2) usp_cancel_reservation   : PENDING/CONFIRMED -> CANCELLED. Girişe 24 saatten fazla varsa
                                  %50 iade, yoksa iade yok. İade, bölünmüş ödemeye orantılı dağıtılır.
    3) usp_expire_reservations  : 30 dakikada ödenmemiş PENDING'leri EXPIRED yapar (dakikalık iş).
    4) usp_mark_no_show         : gelmeyen CONFIRMED misafiri NO_SHOW yapar (resepsiyon).
  ORTAK KALIP (docs/project-contract.md bölüm 8.2)
    - SET XACT_ABORT ON + TRY/CATCH: hata olursa her şey geri alınır, hata numarasıyla yukarı iletilir.
    - Önce sp_getapplock 'reservation:<id>': aynı rezervasyona aynı anda iki işlem
      (ör. hem ödeme hem iptal) gelirse sıraya girer.
    - Sonra rezervasyon satırı UPDLOCK ile okunur: okunan durum transaction boyunca değişemez.
    - Yetki fn_actor_can_act (V005) ile; durum geçişinin doğruluğu ayrıca V003 trigger'ında.
  NEDEN TRANSACTION? (hocanın sorusu)
    Ödemede 4 yazma var: payment_operations, payments, reservations (CONFIRMED), email_outbox.
    Bunlardan biri yazılıp diğeri yazılmazsa "parası alınmış ama onaylanmamış" rezervasyon kalır.
    Transaction ile ya HEPSİ ya HİÇBİRİ olur (atomiklik).
  İDEMPOTENTLİK (aynı isteğin iki kez gelmesi)
    Ağ koptu, kullanıcı "Öde"ye iki kez bastı: ikinci çağrı yeni tahsilat ÜRETMEZ, ilk sonucu döner.
    Güvence UNIQUE(reservation_id, operation_type) kısıtı (V002): aynı rezervasyonda ikinci
    ROOM_PAYMENT veya CANCELLATION işlemi açılamaz. İptal için de aynısı geçerli.
  HATA KODLARI: 51002 süre doldu, 51003 durum, 51004 tutar, 51007 yetki, 51010 veri.
  BAĞLANTILAR
    - Tablolar: reservations, reservation_nights, payment_operations, payments, email_outbox (V002).
    - Trigger'lar: V003 kilitleri boşaltır (CANCELLED/EXPIRED/NO_SHOW), V004 ödeme kurallarını
      denetler ve hepsini audit_logs'a yazar.
    - Test: database/tests/07_payment_cancel_expire.sql.
    - Backend 11. gün: POST /reservations/{id}/payment, /cancel, /reception/.../no-show ve
      dakikada bir çalışan @Scheduled süre dolumu işi.
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) usp_pay_reservation — demo ödeme ve onay
--    @PartsJson örneği: [{"methodCode":"CARD","amount":"1200.00"},{"methodCode":"CASH","amount":"800.00"}]
--    Parçaların toplamı rezervasyonun gece fiyatları toplamına TAM eşit olmalı.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_pay_reservation
    @ActorUserId    int,
    @ReservationId  int,
    @PartsJson      nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @nowUtc datetime2(3) = SYSUTCDATETIME();
    DECLARE @status varchar(20), @hotelId int, @guestId int, @expiresAt datetime2(3),
            @total decimal(12,2), @paid decimal(12,2), @opId int, @staffId int, @lockResult int,
            @email nvarchar(254);
    -- Ödeme parçaları JSON'dan bu tabloya açılır.
    DECLARE @parts TABLE (method_code varchar(30), amount decimal(12,2));

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Rezervasyon bazında uygulama kilidi (aynı rezervasyona eşzamanlı ödeme/iptal sıraya girer).
        DECLARE @resource nvarchar(255) = CONCAT(N'reservation:', @ReservationId);
        EXEC @lockResult = sp_getapplock @Resource = @resource, @LockMode = 'Exclusive',
                                         @LockOwner = 'Transaction', @LockTimeout = 5000;
        IF @lockResult < 0
            THROW 51001, N'Rezervasyon şu an başka bir işlemde, lütfen tekrar deneyin.', 1;

        -- Rezervasyonu ve otelini oku. UPDLOCK: transaction bitene kadar başkası bu satırı değiştiremez.
        SELECT @status = r.status, @hotelId = rt.hotel_id, @guestId = r.booker_guest_id,
               @expiresAt = r.hold_expires_at
        FROM dbo.reservations AS r WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.rooms        AS rm ON rm.id = r.room_id
        JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
        WHERE r.id = @ReservationId;

        IF @status IS NULL
            THROW 51010, N'Rezervasyon bulunamadı.', 1;
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, @guestId) = 0
            THROW 51007, N'Bu işlem için yetkiniz yok.', 1;

        -- İdempotentlik: zaten ödenmişse yeni tahsilat yapmadan mevcut sonucu döndür.
        IF @status = 'CONFIRMED'
           AND EXISTS (SELECT 1 FROM dbo.payment_operations
                       WHERE reservation_id = @ReservationId AND operation_type = 'ROOM_PAYMENT')
        BEGIN
            COMMIT TRANSACTION;
            SELECT r.id AS reservation_id, r.status, r.confirmed_at,
                   (SELECT SUM(unit_price) FROM dbo.reservation_nights WHERE reservation_id = r.id) AS total_room_amount
            FROM dbo.reservations AS r WHERE r.id = @ReservationId;
            RETURN;
        END

        IF @status <> 'PENDING'
            THROW 51003, N'Yalnızca ödeme bekleyen (PENDING) rezervasyon ödenebilir.', 1;

        -- Sunucu saati yetkilidir: tam son anda (now >= süre sonu) ödeme kabul edilmez.
        IF @nowUtc >= @expiresAt
            THROW 51002, N'Ödeme süresi doldu; lütfen yeniden arama yapın.', 1;

        -- JSON'u aç ve doğrula. ISJSON: metin geçerli JSON mu?
        -- OPENJSON ... WITH: her dizi elemanını belirtilen tiplere çevirir ("1200.00" -> decimal).
        IF @PartsJson IS NULL OR ISJSON(@PartsJson) <> 1
            THROW 51010, N'Ödeme bilgisi geçerli bir JSON değil.', 1;
        INSERT INTO @parts (method_code, amount)
        SELECT j.methodCode, j.amount
        FROM OPENJSON(@PartsJson)
             WITH (methodCode varchar(30) '$.methodCode', amount decimal(12,2) '$.amount') AS j;

        IF NOT EXISTS (SELECT 1 FROM @parts)
           OR EXISTS (SELECT 1 FROM @parts WHERE method_code IS NULL OR amount IS NULL OR amount <= 0)
            THROW 51010, N'Her ödeme parçasında yöntem ve pozitif tutar olmalı.', 1;
        -- Bilinmeyen ya da pasif ödeme yöntemi var mı?
        IF EXISTS (SELECT 1 FROM @parts AS p
                   LEFT JOIN dbo.payment_methods AS pm ON pm.code = p.method_code AND pm.is_active = 1
                   WHERE pm.id IS NULL)
            THROW 51010, N'Geçersiz ödeme yöntemi.', 1;

        -- Tutar kontrolü: parçaların toplamı = gece fiyatlarının toplamı (snapshot'tan).
        SELECT @total = SUM(unit_price) FROM dbo.reservation_nights WHERE reservation_id = @ReservationId;
        SELECT @paid  = SUM(amount) FROM @parts;
        IF @total IS NULL OR @paid <> @total
            THROW 51004, N'Ödeme toplamı oda bedeline eşit olmalı.', 1;

        -- Ödemeyi personel aldıysa (resepsiyon) kaydedilir; misafir online ödediyse NULL.
        SELECT @staffId = staff_id FROM dbo.users WHERE id = @ActorUserId;

        -- Yazmalar: işlem başlığı -> ödeme satırları -> rezervasyon onayı -> e-posta kuyruğu.
        INSERT INTO dbo.payment_operations (reservation_id, operation_type)
        VALUES (@ReservationId, 'ROOM_PAYMENT');
        SET @opId = SCOPE_IDENTITY();

        -- stay_id NULL: henüz konaklama yok; check-in (7. gün) bu satırları konaklamaya bağlar.
        INSERT INTO dbo.payments (operation_id, stay_id, payment_method_id, entry_type, amount, received_by_staff_id)
        SELECT @opId, NULL, pm.id, 'CHARGE', p.amount, @staffId
        FROM @parts AS p
        JOIN dbo.payment_methods AS pm ON pm.code = p.method_code;

        UPDATE dbo.reservations
        SET status = 'CONFIRMED', confirmed_at = @nowUtc
        WHERE id = @ReservationId;

        -- Onay e-postası doğrudan gönderilmez, kuyruğa yazılır (outbox deseni): SMTP çökse bile
        -- onay geri alınmaz; 16. gündeki iş kuyruktan okuyup gönderir. Adres: misafirin e-postası,
        -- yoksa misafirin kullanıcı hesabının e-postası; ikisi de yoksa e-posta atlanır.
        SELECT @email = COALESCE(g.email, u.email)
        FROM dbo.guests AS g
        LEFT JOIN dbo.users AS u ON u.guest_id = g.id
        WHERE g.id = @guestId;
        IF @email IS NOT NULL
            INSERT INTO dbo.email_outbox (reservation_id, event_type, recipient_email)
            VALUES (@ReservationId, 'RESERVATION_CONFIRMED', @email);

        COMMIT TRANSACTION;

        SELECT @ReservationId AS reservation_id, 'CONFIRMED' AS status, @nowUtc AS confirmed_at,
               @total AS total_room_amount;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-------------------------------------------------------------------------------
-- 2) usp_cancel_reservation — iptal ve demo iade
--    İade kuralı (docs/project-contract.md bölüm 4.4):
--      - PENDING (ödenmemiş): iade yok.
--      - CONFIRMED: planlanan giriş zamanı (giriş günü 14.00 İstanbul = 11.00 UTC) ile şimdi
--        arasında en az 24 saat varsa oda bedelinin %50'si, yoksa %0.
--    Bölünmüş ödemede iade her tahsilata orantılı dağıtılır; yuvarlama farkı (kuruş) son satıra
--    eklenir ki toplam tam tutsun. Her iade satırı asıl tahsilatını (original_payment_id) gösterir.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_cancel_reservation
    @ActorUserId    int,
    @ReservationId  int,
    @Reason         nvarchar(300),
    @RefundAmount   decimal(12,2) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @nowUtc datetime2(3) = SYSUTCDATETIME();
    DECLARE @status varchar(20), @hotelId int, @guestId int, @checkIn date, @checkInUtc datetime2(3),
            @paid decimal(12,2), @roomOpId int, @cancelOpId int, @staffId int, @lockResult int;
    -- İade dağıtımı için çalışma tablosu: rn = 1 en son tahsilat (kuruş farkı ona eklenir).
    DECLARE @charges TABLE (payment_id int, method_id int, amount decimal(12,2), rn int, part decimal(12,2));

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @resource nvarchar(255) = CONCAT(N'reservation:', @ReservationId);
        EXEC @lockResult = sp_getapplock @Resource = @resource, @LockMode = 'Exclusive',
                                         @LockOwner = 'Transaction', @LockTimeout = 5000;
        IF @lockResult < 0
            THROW 51001, N'Rezervasyon şu an başka bir işlemde, lütfen tekrar deneyin.', 1;

        SELECT @status = r.status, @hotelId = rt.hotel_id, @guestId = r.booker_guest_id,
               @checkIn = r.check_in_date
        FROM dbo.reservations AS r WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.rooms        AS rm ON rm.id = r.room_id
        JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
        WHERE r.id = @ReservationId;

        IF @status IS NULL
            THROW 51010, N'Rezervasyon bulunamadı.', 1;
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, @guestId) = 0
            THROW 51007, N'Bu işlem için yetkiniz yok.', 1;

        -- İdempotentlik: zaten iptal edilmişse ikinci iade üretme, ilk iadenin tutarını döndür.
        IF @status = 'CANCELLED'
        BEGIN
            SELECT @RefundAmount = ISNULL(SUM(p.amount), 0)
            FROM dbo.payment_operations AS po
            JOIN dbo.payments AS p ON p.operation_id = po.id
            WHERE po.reservation_id = @ReservationId AND po.operation_type = 'CANCELLATION';
            COMMIT TRANSACTION;
            SELECT @ReservationId AS reservation_id, 'CANCELLED' AS status, @RefundAmount AS refund_amount;
            RETURN;
        END

        -- Check-in yapılmış, tamamlanmış, süresi dolmuş, gelmemiş rezervasyon iptal edilemez.
        IF @status NOT IN ('PENDING', 'CONFIRMED')
            THROW 51003, N'Bu rezervasyon iptal edilemez.', 1;
        IF @Reason IS NULL OR LTRIM(RTRIM(@Reason)) = N''
            THROW 51010, N'İptal gerekçesi zorunludur.', 1;

        SET @RefundAmount = 0;
        IF @status = 'CONFIRMED'
        BEGIN
            -- Oda ödemesi işlemi ve toplam tahsilat
            SELECT @roomOpId = id FROM dbo.payment_operations
            WHERE reservation_id = @ReservationId AND operation_type = 'ROOM_PAYMENT';
            SELECT @paid = ISNULL(SUM(amount), 0) FROM dbo.payments
            WHERE operation_id = @roomOpId AND entry_type = 'CHARGE';

            -- 24 saat eşiği: giriş günü 00.00 + 11 saat = 14.00 İstanbul (UTC+3) => 11.00 UTC.
            SET @checkInUtc = DATEADD(hour, 11, CAST(@checkIn AS datetime2(3)));
            IF DATEADD(hour, 24, @nowUtc) <= @checkInUtc
                SET @RefundAmount = ROUND(@paid * 0.50, 2);
        END

        IF @RefundAmount > 0
        BEGIN
            SELECT @staffId = staff_id FROM dbo.users WHERE id = @ActorUserId;

            INSERT INTO dbo.payment_operations (reservation_id, operation_type)
            VALUES (@ReservationId, 'CANCELLATION');
            SET @cancelOpId = SCOPE_IDENTITY();

            -- Orantılı dağıtım: her tahsilat için ROUND(tutar * iade / toplam, 2)...
            INSERT INTO @charges (payment_id, method_id, amount, rn)
            SELECT id, payment_method_id, amount, ROW_NUMBER() OVER (ORDER BY id DESC)
            FROM dbo.payments
            WHERE operation_id = @roomOpId AND entry_type = 'CHARGE';

            UPDATE @charges SET part = ROUND(amount * @RefundAmount / @paid, 2) WHERE rn > 1;
            -- ...son satır (rn = 1) ise kalan: iade - diğerlerinin toplamı. Böylece toplam kuruşu kuruşuna tutar.
            UPDATE @charges
            SET part = @RefundAmount - ISNULL((SELECT SUM(part) FROM @charges WHERE rn > 1), 0)
            WHERE rn = 1;

            -- İade, asıl ödemenin yöntemiyle yapılır (kartla ödenen karta iade edilir).
            -- V004 tr_payments_validate: iade toplamı asıl tutarı aşamaz, aynı rezervasyona ait olmalı.
            INSERT INTO dbo.payments (operation_id, stay_id, payment_method_id, entry_type, amount,
                                      original_payment_id, received_by_staff_id)
            SELECT @cancelOpId, NULL, method_id, 'REFUND', part, payment_id, @staffId
            FROM @charges
            WHERE part > 0;   -- çok küçük parçada 0'a yuvarlanan satır yazılmaz (CHECK amount > 0)
        END

        -- Durum CANCELLED olunca V003 trigger'ı oda kilitlerini siler; oda tekrar satılabilir.
        UPDATE dbo.reservations
        SET status = 'CANCELLED', cancelled_at = @nowUtc, cancellation_reason = @Reason
        WHERE id = @ReservationId;

        COMMIT TRANSACTION;

        SELECT @ReservationId AS reservation_id, 'CANCELLED' AS status, @RefundAmount AS refund_amount;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-------------------------------------------------------------------------------
-- 3) usp_expire_reservations — süresi dolan blokajları kapatma
--    Backend'deki @Scheduled iş (11. gün) dakikada bir çağırır. Ayrıca V005'teki hold procedure'ü
--    kendi oda tipi için aynı işi yapar, arama da süresi dolmuş PENDING'i engel saymaz; yani iş
--    çalışmasa bile sistem yanlış "dolu" göstermez, bu procedure sadece veriyi temizler.
--    @NowUtc yalnızca TEST içindir (zamanı ileri sarmak için); API bu parametreyi asla geçmez.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_expire_reservations
    @NowUtc        datetime2(3) = NULL,
    @ExpiredCount  int          = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @now datetime2(3) = COALESCE(@NowUtc, SYSUTCDATETIME());
    DECLARE @expired TABLE (id int);   -- hangi rezervasyonlar kapatıldı (sayım ve log için)

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Küme halinde tek UPDATE: 100 rezervasyon da olsa tek komut. V003 trigger'ı hepsinin
        -- kilitlerini, V004 trigger'ı hepsinin logunu set-based işler.
        -- OUTPUT ... INTO: güncellenen satırların id'lerini yakalar (@@ROWCOUNT yerine; trigger'lar
        -- çalıştıktan sonra @@ROWCOUNT güvenilir olmayabilir).
        UPDATE dbo.reservations
        SET status = 'EXPIRED'
        OUTPUT inserted.id INTO @expired (id)
        WHERE status = 'PENDING'
          AND hold_expires_at <= @now;

        SELECT @ExpiredCount = COUNT(*) FROM @expired;

        COMMIT TRANSACTION;

        SELECT @ExpiredCount AS expired_count;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-------------------------------------------------------------------------------
-- 4) usp_mark_no_show — gelmedi kaydı
--    Kural: giriş gününün ERTESİ günü 14.00'ten (İstanbul) sonra hâlâ gelmemiş CONFIRMED
--    rezervasyonu yalnızca o otelin personeli NO_SHOW yapabilir. İade yoktur; V003 trigger'ı
--    oda kilitlerini kaldırır. Neden ertesi gün? Misafir gece geç gelebilir; erken işaretlenirse
--    oda başkasına satılır ve gelen misafir odasız kalır.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_mark_no_show
    @ActorUserId    int,
    @ReservationId  int,
    @Reason         nvarchar(300)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @nowUtc datetime2(3) = SYSUTCDATETIME();
    DECLARE @status varchar(20), @hotelId int, @checkIn date, @lockResult int;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @resource nvarchar(255) = CONCAT(N'reservation:', @ReservationId);
        EXEC @lockResult = sp_getapplock @Resource = @resource, @LockMode = 'Exclusive',
                                         @LockOwner = 'Transaction', @LockTimeout = 5000;
        IF @lockResult < 0
            THROW 51001, N'Rezervasyon şu an başka bir işlemde, lütfen tekrar deneyin.', 1;

        SELECT @status = r.status, @hotelId = rt.hotel_id, @checkIn = r.check_in_date
        FROM dbo.reservations AS r WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.rooms        AS rm ON rm.id = r.room_id
        JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
        WHERE r.id = @ReservationId;

        IF @status IS NULL
            THROW 51010, N'Rezervasyon bulunamadı.', 1;
        -- @GuestId NULL verilir: böylece misafir hesabı hiçbir zaman eşleşmez, sadece personel geçer.
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, NULL) = 0
            THROW 51007, N'Gelmedi kaydını yalnızca otelin personeli yapabilir.', 1;
        IF @status <> 'CONFIRMED'
            THROW 51003, N'Yalnızca onaylı (CONFIRMED) rezervasyon gelmedi olarak işaretlenebilir.', 1;
        -- Ertesi gün 14.00 İstanbul = (giriş + 1 gün) 11.00 UTC
        IF @nowUtc < DATEADD(hour, 11, CAST(DATEADD(day, 1, @checkIn) AS datetime2(3)))
            THROW 51003, N'Gelmedi kaydı ancak giriş gününün ertesi 14.00''ten sonra yapılabilir.', 1;
        IF @Reason IS NULL OR LTRIM(RTRIM(@Reason)) = N''
            THROW 51010, N'Gerekçe zorunludur.', 1;

        -- cancellation_reason sütunu genel "kapanış gerekçesi" olarak kullanılır (iptal ve gelmedi).
        UPDATE dbo.reservations
        SET status = 'NO_SHOW', cancellation_reason = @Reason
        WHERE id = @ReservationId;

        COMMIT TRANSACTION;

        SELECT @ReservationId AS reservation_id, 'NO_SHOW' AS status;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V006', N'V006__payment_cancel_expire.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V007__check_in_and_services.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V007__check_in_and_services.sql — CHECK-IN, ODA DURUMU TRIGGER'I VE EK HİZMETLER
================================================================================
  NE YAPAR?
    1) tr_stays_room_status   : stays tablosundaki check-in ve check-out'a göre odanın
                                durumunu değiştirir (hocanın "oda durumu trigger'ı" şartı):
                                  check-in  (INSERT)                    -> oda OCCUPIED
                                  check-out (actual_check_out_at doldu) -> oda CLEANING + açık temizlik işi
    2) usp_check_in           : ödenmiş CONFIRMED rezervasyonu konaklamaya çevirir (CHECKED_IN).
    3) usp_add_stay_service   : açık konaklamaya ek hizmet (kahvaltı, spa...) ekler.
    4) usp_void_stay_service  : yanlış girilen hizmeti gerekçeyle VOID yapar (silmez).
  NEDEN ODA DURUMU TRIGGER'DA?
    Oda durumunun TEK sahibi bu trigger'dır; Java veya procedure'ler rooms.status'a yazmaz.
    Böylece "konaklama başladı ama oda hâlâ AVAILABLE görünüyor" gibi tutarsızlık olamaz:
    konaklama satırı ile oda durumu aynı transaction'da, aynı kuralla değişir.
  KURALLAR (docs/project-contract.md bölüm 4 ve 8.1)
    - Check-in yalnızca AVAILABLE odaya yapılır (temizlikteki veya bakımdaki odaya misafir girmez).
    - Bir odada aynı anda en fazla bir açık konaklama olabilir.
    - Check-in/out yapan personel o otelin aktif personeli (veya otelsiz genel müdür) olmalı.
    - Check-out geri alınamaz; check-in bilgileri sonradan değiştirilemez.
    - Hizmet fiyatı işlem anındaki katalog fiyatından kopyalanır (snapshot).
  HATA KODLARI: 51003 durum (oda hazır değil, kapalı konaklama...), 51004 tutar (ödeme eksik),
                51007 yetki, 51010 veri.
  BAĞLANTILAR
    - Tablolar: stays, rooms, cleaning_tasks, stay_services, extra_services, payments (V001/V002).
    - V008 (Efe): check-out procedure'ü stays'i günceller, bu trigger odayı CLEANING yapar;
      tr_cleaning_tasks_room_status temizlik bitince odayı AVAILABLE yapar.
    - seed/002_demo_data.sql: geçmiş konaklamaları oda oda, kronolojik sırayla bu trigger'dan geçirir.
    - Test: database/tests/09_check_in_and_services.sql.
    - Backend 11. gün: resepsiyon ekranı check-in ve hizmet ekleme butonları.
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) tr_stays_room_status
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_stays_room_status
ON dbo.stays
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- a) Değiştirilemez alanlar: check-in zamanı/personeli ve rezervasyon bağı; ayrıca
    --    yapılmış check-out geri alınamaz (oda başkasına verilmiş olabilir).
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE i.reservation_id     <> d.reservation_id
           OR i.actual_check_in_at <> d.actual_check_in_at
           OR i.check_in_staff_id  <> d.check_in_staff_id
           OR (d.actual_check_out_at IS NOT NULL
               AND (i.actual_check_out_at IS NULL OR i.actual_check_out_at <> d.actual_check_out_at)))
        THROW 51010, N'Check-in bilgileri ve yapılmış check-out değiştirilemez.', 1;

    -- Bu komutla etkilenen konaklamaların odası ve oteli (inserted -> reservations -> rooms -> room_types).
    -- Tablo değişkenine alınır ki aşağıdaki kontrollerde aynı JOIN tekrar tekrar yazılmasın.
    DECLARE @rows TABLE (
        stay_id int PRIMARY KEY, room_id int, hotel_id int, room_status varchar(20),
        is_check_in bit, is_check_out bit, check_in_staff_id int, check_out_staff_id int,
        check_out_at datetime2(3));
    INSERT INTO @rows
    SELECT i.id, r.room_id, rt.hotel_id, rm.status,
           CASE WHEN d.id IS NULL THEN 1 ELSE 0 END,                                   -- yeni satır = check-in
           CASE WHEN d.id IS NOT NULL AND d.actual_check_out_at IS NULL
                     AND i.actual_check_out_at IS NOT NULL THEN 1 ELSE 0 END,          -- çıkış yeni doldu = check-out
           i.check_in_staff_id, i.check_out_staff_id, i.actual_check_out_at
    FROM inserted AS i
    LEFT JOIN deleted AS d ON d.id = i.id
    JOIN dbo.reservations AS r  ON r.id  = i.reservation_id
    JOIN dbo.rooms        AS rm ON rm.id = r.room_id
    JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id;

    -- b) Personel o otelin aktif personeli mi? (Genel müdürün hotel_id'si NULL: her otelde geçerli.)
    IF EXISTS (
        SELECT 1 FROM @rows AS x
        WHERE (x.is_check_in = 1 AND NOT EXISTS (
                   SELECT 1 FROM dbo.staff s WHERE s.id = x.check_in_staff_id AND s.is_active = 1
                     AND s.job_title IN ('RECEPTION', 'MANAGER') AND (s.hotel_id = x.hotel_id OR s.hotel_id IS NULL)))
           OR (x.is_check_out = 1 AND NOT EXISTS (
                   SELECT 1 FROM dbo.staff s WHERE s.id = x.check_out_staff_id AND s.is_active = 1
                     AND s.job_title IN ('RECEPTION', 'MANAGER') AND (s.hotel_id = x.hotel_id OR s.hotel_id IS NULL))))
        THROW 51007, N'Check-in/out bu otelin resepsiyon personeli tarafından yapılmalıdır.', 1;

    -- c) Check-in: oda AVAILABLE olmalı (CLEANING / MAINTENANCE / OCCUPIED odaya misafir girmez).
    IF EXISTS (SELECT 1 FROM @rows WHERE is_check_in = 1 AND room_status <> 'AVAILABLE')
        THROW 51003, N'Oda check-in için hazır değil (temizlikte, bakımda veya dolu).', 1;

    -- d) Bir odada en fazla bir açık konaklama. Tabloya bakılır (AFTER trigger: yeni satırlar dahil);
    --    aynı komutla aynı odaya iki check-in de böylece yakalanır.
    IF EXISTS (
        SELECT 1
        FROM dbo.stays AS s
        JOIN dbo.reservations AS r ON r.id = s.reservation_id
        WHERE s.actual_check_out_at IS NULL
          AND r.room_id IN (SELECT room_id FROM @rows WHERE is_check_in = 1)
        GROUP BY r.room_id
        HAVING COUNT(*) > 1)
        THROW 51003, N'Bu odada zaten açık bir konaklama var.', 1;

    -- e) Oda durumları. rooms güncellemesi tr_rooms_validate'i (V004) de tetikler; o sadece
    --    numara/tip değişimini denetler, durum değişimine karışmaz.
    UPDATE rm SET status = 'OCCUPIED'
    FROM dbo.rooms AS rm
    WHERE rm.id IN (SELECT room_id FROM @rows WHERE is_check_in = 1);

    UPDATE rm SET status = 'CLEANING'
    FROM dbo.rooms AS rm
    WHERE rm.id IN (SELECT room_id FROM @rows WHERE is_check_out = 1);

    -- f) Check-out'ta atanmamış (PENDING) temizlik işi açılır. created_at = çıkış zamanı: iş,
    --    misafir çıktığı an doğmuş sayılır (raporlarda "temizlik ne kadar sürdü" hesabı için).
    --    UX_cleaning_tasks_open_room (V002): odada zaten açık iş varsa ikincisi açılamaz.
    INSERT INTO dbo.cleaning_tasks (room_id, created_by_staff_id, status, created_at)
    SELECT room_id, check_out_staff_id, 'PENDING', check_out_at
    FROM @rows
    WHERE is_check_out = 1;
END;
GO

-------------------------------------------------------------------------------
-- 2) usp_check_in — check-in
--    Şartlar: rezervasyon CONFIRMED; oda bedeli tamamen ödenmiş; bugün (İstanbul) giriş günü
--    ile çıkış günü arasında; oda AVAILABLE; işlemi yapan o otelin personeli.
--    Yapılanlar (tek transaction): stays satırı (trigger odayı OCCUPIED yapar) -> ön ödemeler
--    bu konaklamaya bağlanır -> rezervasyon CHECKED_IN.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_check_in
    @ActorUserId    int,
    @ReservationId  int,
    @StayId         int = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @nowUtc datetime2(3) = SYSUTCDATETIME();
    DECLARE @today  date         = CAST(dbo.fn_istanbul_now() AS date);
    DECLARE @status varchar(20), @hotelId int, @roomStatus varchar(20), @checkIn date, @checkOut date,
            @staffId int, @due decimal(12,2), @netPaid decimal(12,2), @lockResult int;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Aynı rezervasyona eşzamanlı işlem (ör. iptal) sıraya girsin (V006 ile aynı kaynak adı).
        DECLARE @resource nvarchar(255) = CONCAT(N'reservation:', @ReservationId);
        EXEC @lockResult = sp_getapplock @Resource = @resource, @LockMode = 'Exclusive',
                                         @LockOwner = 'Transaction', @LockTimeout = 5000;
        IF @lockResult < 0
            THROW 51001, N'Rezervasyon şu an başka bir işlemde, lütfen tekrar deneyin.', 1;

        SELECT @status = r.status, @hotelId = rt.hotel_id, @roomStatus = rm.status,
               @checkIn = r.check_in_date, @checkOut = r.check_out_date
        FROM dbo.reservations AS r WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.rooms        AS rm WITH (UPDLOCK) ON rm.id = r.room_id
        JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
        WHERE r.id = @ReservationId;

        IF @status IS NULL
            THROW 51010, N'Rezervasyon bulunamadı.', 1;
        -- Misafir kendi check-in'ini yapamaz: @GuestId NULL => sadece personel geçer.
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, NULL) = 0
            THROW 51007, N'Check-in yalnızca otel personeli tarafından yapılabilir.', 1;
        IF @status <> 'CONFIRMED'
            THROW 51003, N'Yalnızca onaylı (CONFIRMED) rezervasyona check-in yapılabilir.', 1;
        IF @today < @checkIn OR @today >= @checkOut
            THROW 51003, N'Check-in yalnızca giriş günü ile çıkış günü arasında yapılabilir.', 1;
        IF @roomStatus <> 'AVAILABLE'
            THROW 51003, N'Oda henüz hazır değil (temizlik veya bakım).', 1;

        -- Oda bedeli tam ödenmiş mi? Net = tahsilat - iade (bu rezervasyonun tüm işlemleri).
        SELECT @due = SUM(unit_price) FROM dbo.reservation_nights WHERE reservation_id = @ReservationId;
        SELECT @netPaid = ISNULL(SUM(CASE p.entry_type WHEN 'CHARGE' THEN p.amount ELSE -p.amount END), 0)
        FROM dbo.payments AS p
        JOIN dbo.payment_operations AS po ON po.id = p.operation_id
        WHERE po.reservation_id = @ReservationId;
        IF @netPaid < @due
            THROW 51004, N'Oda bedeli tamamen ödenmeden check-in yapılamaz.', 1;

        SELECT @staffId = staff_id FROM dbo.users WHERE id = @ActorUserId;

        -- Konaklama satırı: tr_stays_room_status burada çalışır, odayı OCCUPIED yapar.
        INSERT INTO dbo.stays (reservation_id, actual_check_in_at, check_in_staff_id)
        VALUES (@ReservationId, @nowUtc, @staffId);
        SET @StayId = SCOPE_IDENTITY();

        -- Rezervasyonda alınan ön ödemeler artık bu konaklamaya ait (V004 bu tek güncellemeye izin verir).
        UPDATE p SET stay_id = @StayId
        FROM dbo.payments AS p
        JOIN dbo.payment_operations AS po ON po.id = p.operation_id
        WHERE po.reservation_id = @ReservationId AND p.stay_id IS NULL;

        UPDATE dbo.reservations SET status = 'CHECKED_IN' WHERE id = @ReservationId;

        COMMIT TRANSACTION;

        SELECT @StayId AS stay_id, @ReservationId AS reservation_id, 'CHECKED_IN' AS status, @nowUtc AS checked_in_at;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-------------------------------------------------------------------------------
-- 3) usp_add_stay_service — ek hizmet ekleme
--    Hizmet aynı otelin aktif kataloğundan olmalı; birim fiyat katalogdan kopyalanır, istemciden
--    fiyat ALINMAZ (fiyatı kullanıcı belirleyemesin). Adet 1..100.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_add_stay_service
    @ActorUserId     int,
    @StayId          int,
    @ExtraServiceId  int,
    @Quantity        int,
    @StayServiceId   int = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @hotelId int, @checkOutAt datetime2(3), @found bit = 0, @price decimal(12,2), @staffId int;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Konaklama ve oteli; UPDLOCK: eşzamanlı check-out ile yarışmasın.
        SELECT @found = 1, @hotelId = rt.hotel_id, @checkOutAt = s.actual_check_out_at
        FROM dbo.stays        AS s WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
        JOIN dbo.rooms        AS rm ON rm.id = r.room_id
        JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
        WHERE s.id = @StayId;

        IF @found = 0
            THROW 51010, N'Konaklama bulunamadı.', 1;
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, NULL) = 0
            THROW 51007, N'Hizmeti yalnızca otel personeli ekleyebilir.', 1;
        IF @checkOutAt IS NOT NULL
            THROW 51003, N'Check-out yapılmış konaklamaya hizmet eklenemez.', 1;
        IF @Quantity IS NULL OR @Quantity < 1 OR @Quantity > 100
            THROW 51010, N'Adet 1 ile 100 arasında olmalıdır.', 1;

        SELECT @price = unit_price
        FROM dbo.extra_services
        WHERE id = @ExtraServiceId AND hotel_id = @hotelId AND is_active = 1;
        IF @price IS NULL
            THROW 51010, N'Hizmet bu otelde bulunamadı veya satışa kapalı.', 1;

        SELECT @staffId = staff_id FROM dbo.users WHERE id = @ActorUserId;

        INSERT INTO dbo.stay_services (stay_id, extra_service_id, quantity, unit_price, added_by_staff_id)
        VALUES (@StayId, @ExtraServiceId, @Quantity, @price, @staffId);
        SET @StayServiceId = SCOPE_IDENTITY();

        COMMIT TRANSACTION;

        SELECT @StayServiceId AS stay_service_id, @price AS unit_price, @Quantity * @price AS line_total;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-------------------------------------------------------------------------------
-- 4) usp_void_stay_service — hizmet iptali (VOID)
--    Kayıt SİLİNMEZ: hesap geçmişi ve audit izi korunur, sadece toplamdan düşer.
--    Yalnızca açık konaklamada ve ACTIVE hizmette; gerekçe zorunlu.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_void_stay_service
    @ActorUserId    int,
    @StayServiceId  int,
    @Reason         nvarchar(300)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @hotelId int, @checkOutAt datetime2(3), @status varchar(10), @staffId int;

    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @status = ss.status, @hotelId = rt.hotel_id, @checkOutAt = s.actual_check_out_at
        FROM dbo.stay_services AS ss WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.stays        AS s  ON s.id  = ss.stay_id
        JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
        JOIN dbo.rooms        AS rm ON rm.id = r.room_id
        JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
        WHERE ss.id = @StayServiceId;

        IF @status IS NULL
            THROW 51010, N'Hizmet kaydı bulunamadı.', 1;
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, NULL) = 0
            THROW 51007, N'Hizmeti yalnızca otel personeli iptal edebilir.', 1;
        IF @checkOutAt IS NOT NULL OR @status <> 'ACTIVE'
            THROW 51003, N'Yalnızca açık konaklamadaki aktif hizmet iptal edilebilir.', 1;
        IF @Reason IS NULL OR LTRIM(RTRIM(@Reason)) = N''
            THROW 51010, N'İptal gerekçesi zorunludur.', 1;

        SELECT @staffId = staff_id FROM dbo.users WHERE id = @ActorUserId;

        -- CK_stay_services_void_fields (V002): VOID için gerekçe, personel ve zaman birlikte dolmalı.
        UPDATE dbo.stay_services
        SET status = 'VOID', void_reason = @Reason, voided_by_staff_id = @staffId, voided_at = SYSUTCDATETIME()
        WHERE id = @StayServiceId;

        COMMIT TRANSACTION;

        SELECT @StayServiceId AS stay_service_id, 'VOID' AS status;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V007', N'V007__check_in_and_services.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V008__check_out.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V008__check_out.sql — HESAP, CHECK-OUT TRANSACTION'I VE TEMİZLİK TRIGGER'I
================================================================================
  NE YAPAR?
    1) fn_stay_bill                    : bir konaklamanın hesabı (oda + hizmet + geç çıkış, ödenen, kalan).
    2) usp_calculate_stay_total        : hesabı yetki kontrolüyle döndürür (resepsiyon ekranı / fatura).
    3) usp_check_out                   : check-out'u TEK TRANSACTION'da yapar (hocanın TRANSACTION şartı).
    4) tr_cleaning_tasks_room_status   : temizlik DONE olunca odayı CLEANING -> AVAILABLE yapar.
  CHECK-OUT ADIMLARI (docs/project-contract.md bölüm 4.5) — hepsi ya birlikte olur ya hiç:
      yetki/durum kontrolü -> (varsa) geç çıkış satırı -> toplam hesaplama -> ödeme parçaları
      -> gerçek çıkış zamanı (tr_stays_room_status: oda CLEANING + temizlik işi)
      -> rezervasyon COMPLETED -> COMMIT
    Herhangi bir adım hata verirse (ör. temizlik işi açılamazsa) ödeme satırları da, çıkış
    zamanı da, COMPLETED da geri alınır. tests/10 bunu yapay bir hatayla KANITLAR.
  NEDEN KALAN BAKİYE SUNUCUDA HESAPLANIR?
    İstemcinin gönderdiği toplam güvenilir değildir (tarayıcıda değiştirilebilir). Procedure
    bakiyeyi kendisi hesaplar; ödeme parçalarının toplamı bakiyeye TAM eşit değilse reddeder.
  GEÇ ÇIKIŞ: resepsiyon açıkça seçerse "son gecenin anlaşılmış fiyatı x 2", bir defa
    (UNIQUE(stay_id, code)). Aynı gün odaya yeni misafir girecekse izin verilmez (51001).
  HATA KODLARI: 51001 geç çıkış çakışması, 51003 durum, 51004 tutar, 51007 yetki, 51010 veri.
  BAĞLANTILAR
    - V007 tr_stays_room_status: çıkış zamanı yazılınca odayı CLEANING yapar ve iş açar.
    - V003 tr_reservations_inventory: COMPLETED geçişine izin verir; erken çıkışta gelecek
      gecelerin kilitlerini bu procedure siler.
    - V004: ödeme satırlarını denetler ve loglar.
    - Test: database/tests/10_check_out_and_rollback.sql. Demo verisi: seed/002_demo_data.sql.
    - Backend 11. gün: resepsiyon "Hesap" ve "Check-out" ekranları.
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) fn_stay_bill — konaklama hesabı (inline tablo fonksiyonu)
--    Tek satır döner. Hem usp_calculate_stay_total hem usp_check_out bunu kullanır; böylece
--    ekranda görülen bakiye ile check-out'ta istenen bakiye AYNI formülden gelir.
--      room_amount        : reservation_nights toplamı (rezervasyon anındaki fiyat snapshot'ı)
--      services_amount    : ACTIVE hizmetlerin adet x birim fiyat toplamı (VOID'ler hariç)
--      adjustments_amount : geç çıkış gibi ek ücretler
--      charged / refunded : bu rezervasyonun TÜM ödeme işlemlerindeki tahsilat ve iadeler
--      net_paid           : charged - refunded
--      balance_amount     : total - net_paid (kalan borç)
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_stay_bill(@StayId int)
RETURNS TABLE
AS
RETURN
    SELECT
        s.id             AS stay_id,
        s.reservation_id AS reservation_id,
        ra.room_amount,
        sv.services_amount,
        ad.adjustments_amount,
        ra.room_amount + sv.services_amount + ad.adjustments_amount                          AS total_amount,
        pa.charged_amount,
        pa.refunded_amount,
        pa.charged_amount - pa.refunded_amount                                               AS net_paid_amount,
        ra.room_amount + sv.services_amount + ad.adjustments_amount
            - (pa.charged_amount - pa.refunded_amount)                                       AS balance_amount
    FROM dbo.stays AS s
    -- Her toplam ayrı bir CROSS APPLY'da hesaplanır. Hepsini tek JOIN'de toplasaydık satırlar
    -- çoğalır (3 hizmet x 2 ödeme = 6 satır) ve toplamlar yanlış çıkardı.
    CROSS APPLY (SELECT ISNULL(SUM(rn.unit_price), 0) AS room_amount
                 FROM dbo.reservation_nights rn WHERE rn.reservation_id = s.reservation_id) AS ra
    CROSS APPLY (SELECT ISNULL(SUM(ss.quantity * ss.unit_price), 0) AS services_amount
                 FROM dbo.stay_services ss WHERE ss.stay_id = s.id AND ss.status = 'ACTIVE') AS sv
    CROSS APPLY (SELECT ISNULL(SUM(sa.amount), 0) AS adjustments_amount
                 FROM dbo.stay_adjustments sa WHERE sa.stay_id = s.id) AS ad
    CROSS APPLY (SELECT ISNULL(SUM(CASE WHEN p.entry_type = 'CHARGE' THEN p.amount ELSE 0 END), 0) AS charged_amount,
                        ISNULL(SUM(CASE WHEN p.entry_type = 'REFUND' THEN p.amount ELSE 0 END), 0) AS refunded_amount
                 FROM dbo.payments p
                 JOIN dbo.payment_operations po ON po.id = p.operation_id
                 WHERE po.reservation_id = s.reservation_id) AS pa
    WHERE s.id = @StayId;
GO

-------------------------------------------------------------------------------
-- 2) usp_calculate_stay_total — hesabı göster
--    Okuma işlemi; transaction açmaz. Personel kendi otelinin, misafir kendi konaklamasının
--    hesabını görebilir (fn_actor_can_act).
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_calculate_stay_total
    @ActorUserId  int,
    @StayId       int
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @hotelId int, @guestId int;
    SELECT @hotelId = rt.hotel_id, @guestId = r.booker_guest_id
    FROM dbo.stays AS s
    JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
    JOIN dbo.rooms        AS rm ON rm.id = r.room_id
    JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
    WHERE s.id = @StayId;

    IF @hotelId IS NULL
        THROW 51010, N'Konaklama bulunamadı.', 1;
    IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, @guestId) = 0
        THROW 51007, N'Bu hesabı görme yetkiniz yok.', 1;

    SELECT * FROM dbo.fn_stay_bill(@StayId);
END;
GO

-------------------------------------------------------------------------------
-- 3) usp_check_out — atomik check-out
--    @PartsJson: kalan bakiyenin ödeme parçaları, ör. [{"methodCode":"CARD","amount":"600.00"}].
--    Bakiye 0 ise NULL veya '[]' verilir; sıfır tutarlı yapay ödeme satırı yazılmaz.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_check_out
    @ActorUserId   int,
    @StayId        int,
    @LateCheckout  bit           = 0,
    @PartsJson     nvarchar(max) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;   -- adımlardan biri hata verirse transaction'ın TAMAMI geri alınır

    DECLARE @nowUtc datetime2(3) = SYSUTCDATETIME();
    DECLARE @today  date         = CAST(dbo.fn_istanbul_now() AS date);
    DECLARE @reservationId int, @status varchar(20), @hotelId int, @roomId int, @checkOut date,
            @checkOutAt datetime2(3), @staffId int, @balance decimal(12,2), @paid decimal(12,2),
            @lastNight decimal(12,2), @opId int, @lockResult int;
    DECLARE @parts TABLE (method_code varchar(30), amount decimal(12,2));

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Konaklamanın rezervasyonu: kilit adı rezervasyona göre (V006/V007 ile aynı sıra).
        SELECT @reservationId = reservation_id FROM dbo.stays WHERE id = @StayId;
        IF @reservationId IS NULL
            THROW 51010, N'Konaklama bulunamadı.', 1;

        DECLARE @resource nvarchar(255) = CONCAT(N'reservation:', @reservationId);
        EXEC @lockResult = sp_getapplock @Resource = @resource, @LockMode = 'Exclusive',
                                         @LockOwner = 'Transaction', @LockTimeout = 5000;
        IF @lockResult < 0
            THROW 51001, N'Rezervasyon şu an başka bir işlemde, lütfen tekrar deneyin.', 1;

        -- Durumu kilitleyerek oku (UPDLOCK): okuduğumuz durum COMMIT'e kadar değişemez.
        SELECT @status = r.status, @hotelId = rt.hotel_id, @roomId = r.room_id,
               @checkOut = r.check_out_date, @checkOutAt = s.actual_check_out_at
        FROM dbo.stays        AS s WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.reservations AS r WITH (UPDLOCK, ROWLOCK) ON r.id = s.reservation_id
        JOIN dbo.rooms        AS rm ON rm.id = r.room_id
        JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
        WHERE s.id = @StayId;

        -- 1) Yetki ve durum
        IF dbo.fn_actor_can_act(@ActorUserId, @hotelId, NULL) = 0
            THROW 51007, N'Check-out yalnızca otel personeli tarafından yapılabilir.', 1;
        IF @checkOutAt IS NOT NULL OR @status <> 'CHECKED_IN'
            THROW 51003, N'Bu konaklamada check-out yapılamaz (zaten kapanmış).', 1;

        SELECT @staffId = staff_id FROM dbo.users WHERE id = @ActorUserId;

        -- 2) Geç çıkış (isteğe bağlı): aynı gün o odaya giriş yapacak aktif rezervasyon varsa izin yok.
        IF @LateCheckout = 1
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.reservations
                       WHERE room_id = @roomId AND id <> @reservationId
                         AND check_in_date = @checkOut
                         AND (status = 'CONFIRMED' OR (status = 'PENDING' AND hold_expires_at > @nowUtc)))
                THROW 51001, N'Geç çıkış verilemez: odaya bugün yeni misafir girecek.', 1;

            -- Son gecenin anlaşılmış fiyatı (snapshot) x 2.
            SELECT TOP 1 @lastNight = unit_price
            FROM dbo.reservation_nights
            WHERE reservation_id = @reservationId
            ORDER BY night_date DESC;

            INSERT INTO dbo.stay_adjustments (stay_id, code, amount, description, created_by_staff_id)
            VALUES (@StayId, 'LATE_CHECKOUT', @lastNight * 2, N'Geç çıkış: son gece fiyatı x 2', @staffId);
        END

        -- 3) Toplam ve kalan bakiye (geç çıkış satırı eklendikten SONRA hesaplanır).
        SELECT @balance = balance_amount FROM dbo.fn_stay_bill(@StayId);
        IF @balance < 0
            THROW 51004, N'Hesap tutarsız: ödenen tutar toplamı aşıyor.', 1;

        -- 4) Ödeme parçaları: toplamları bakiyeye TAM eşit olmalı.
        IF @PartsJson IS NOT NULL AND LTRIM(RTRIM(@PartsJson)) <> N''
        BEGIN
            IF ISJSON(@PartsJson) <> 1
                THROW 51010, N'Ödeme bilgisi geçerli bir JSON değil.', 1;
            INSERT INTO @parts (method_code, amount)
            SELECT j.methodCode, j.amount
            FROM OPENJSON(@PartsJson)
                 WITH (methodCode varchar(30) '$.methodCode', amount decimal(12,2) '$.amount') AS j;
        END

        IF EXISTS (SELECT 1 FROM @parts WHERE method_code IS NULL OR amount IS NULL OR amount <= 0)
            THROW 51010, N'Her ödeme parçasında yöntem ve pozitif tutar olmalı.', 1;
        IF EXISTS (SELECT 1 FROM @parts AS p
                   LEFT JOIN dbo.payment_methods AS pm ON pm.code = p.method_code AND pm.is_active = 1
                   WHERE pm.id IS NULL)
            THROW 51010, N'Geçersiz ödeme yöntemi.', 1;

        SELECT @paid = ISNULL(SUM(amount), 0) FROM @parts;
        IF @paid <> @balance
            THROW 51004, N'Ödeme toplamı kalan bakiyeye eşit olmalı.', 1;

        IF @balance > 0
        BEGIN
            INSERT INTO dbo.payment_operations (reservation_id, operation_type)
            VALUES (@reservationId, 'CHECKOUT');
            SET @opId = SCOPE_IDENTITY();

            INSERT INTO dbo.payments (operation_id, stay_id, payment_method_id, entry_type, amount, received_by_staff_id)
            SELECT @opId, @StayId, pm.id, 'CHARGE', p.amount, @staffId
            FROM @parts AS p
            JOIN dbo.payment_methods AS pm ON pm.code = p.method_code;
        END

        -- 5) Gerçek çıkış zamanı -> tr_stays_room_status: oda CLEANING + PENDING temizlik işi.
        UPDATE dbo.stays
        SET actual_check_out_at = @nowUtc, check_out_staff_id = @staffId
        WHERE id = @StayId;

        -- 6) Rezervasyon tamamlandı.
        UPDATE dbo.reservations SET status = 'COMPLETED' WHERE id = @reservationId;

        -- 7) Erken çıkış: bugünden sonraki geceler (kullanılmayan) başkasına satılabilsin diye
        --    kilitleri silinir. İade yoktur (sözleşme 4.4). COMPLETED son durum olduğu için V003
        --    trigger'ı bu kilitleri bir daha yazmaz (rezervasyon artık güncellenmez).
        DELETE FROM dbo.room_night_locks
        WHERE reservation_id = @reservationId AND night_date >= @today;

        COMMIT TRANSACTION;

        SELECT * FROM dbo.fn_stay_bill(@StayId);
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-------------------------------------------------------------------------------
-- 4) tr_cleaning_tasks_room_status — temizlik bitince oda satışa hazır
--    Kurallar:
--      - IN_PROGRESS / DONE olan işe o otelin aktif kat görevlisi (HOUSEKEEPING) atanmış olmalı.
--      - DONE olan iş geri açılamaz.
--      - YENİ DONE geçişinde (önceden DONE değildi) oda CLEANING ise AVAILABLE olur. Zaten DONE
--        olan işe ikinci UPDATE ikinci kez oda değiştirmez. Oda MAINTENANCE'a alınmışsa dokunulmaz.
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_cleaning_tasks_room_status
ON dbo.cleaning_tasks
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.id = i.id
               WHERE d.status = 'DONE' AND i.status <> 'DONE')
        THROW 51003, N'Tamamlanmış temizlik işi yeniden açılamaz.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.rooms      AS rm ON rm.id = i.room_id
        JOIN dbo.room_types AS rt ON rt.id = rm.room_type_id
        WHERE i.status IN ('IN_PROGRESS', 'DONE')
          AND NOT EXISTS (SELECT 1 FROM dbo.staff s
                          WHERE s.id = i.assigned_staff_id AND s.is_active = 1
                            AND s.job_title = 'HOUSEKEEPING' AND s.hotel_id = rt.hotel_id))
        THROW 51010, N'Temizlik işi o otelin aktif kat görevlisine atanmalıdır.', 1;

    UPDATE rm SET status = 'AVAILABLE'
    FROM dbo.rooms AS rm
    JOIN inserted  AS i ON i.room_id = rm.id
    JOIN deleted   AS d ON d.id = i.id
    WHERE i.status = 'DONE' AND d.status <> 'DONE'   -- sadece yeni DONE geçişi
      AND rm.status = 'CLEANING';
END;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V008', N'V008__check_out.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V009__reporting_views.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V009__reporting_views.sql — OPERASYON VIEW'LARI VE DOLULUK / GELİR RAPORLARI
================================================================================
  NE YAPAR?
    VIEW'LAR (hocanın "en az 2 view" şartı; docs/project-contract.md bölüm 8.3):
      1) vw_today_arrivals_departures : resepsiyonun "bugün kim geliyor / kim çıkıyor" listesi.
      2) vw_room_operational_status   : her odanın anlık durumu, son temizlik zamanı, açık temizlik işi.
      3) vw_reservation_balance       : her rezervasyonun oda + hizmet + ek ücret toplamı, ödenen, kalan.
      4) vw_cleaning_durations        : biten temizlik işlerinin bekleme ve çalışma süreleri (dakika).
    RAPOR FONKSİYONLARI (bölüm 10'daki kesin tanımlar):
      5) fn_report_period             : bir dönem için doluluk %, net tahsilat, konaklama geliri, iptal oranı.
      6) fn_report_room_type_collection: dönemin net tahsilatı oda tipine göre.
      7) fn_report_top_services       : dönemde en çok kullanılan ek hizmetler.
    PROCEDURE'LER (yetki + doğrulama + sonuç):
      8) usp_report_period            : yönetici "dönem raporu" ekranı (3 sonuç kümesi).
      9) usp_report_monthly           : bir yılın 12 ayı, ay ay (grafik için).
  VIEW Mİ PROCEDURE MÜ?
    View parametre almaz, SELECT gibi okunur ve başka sorgularla JOIN'lenebilir: "şu an" durumunu
    gösteren listeler (bugünkü giriş/çıkış, oda durumu, bakiye) için idealdir. Rapor ise tarih
    aralığı ve otel PARAMETRESİ ister; parametreli ve JOIN'lenebilir olsun diye inline tablo
    fonksiyonu (TVF) yazdık. Yetki kontrolü ve tarih doğrulaması gereken API çağrıları ise
    procedure'den geçer (backend 11. gün: GET /api/v1/admin/reports/...).
  SAYILARIN ÇARPILMAMASI (en sık sorulan hoca sorusu)
    Bir rezervasyonun 2 ödemesi ve 3 hizmeti varsa ödemeler ile hizmetleri aynı JOIN'de
    toplamak 2 x 3 = 6 satır üretir ve SUM'lar katlanır. Burada her toplam AYRI bir alt sorguda
    (CROSS APPLY / CTE) hesaplanır, sonra tek satırda birleştirilir. tests/11 bunu kanıtlar.
  ZAMAN
    Olay zamanları UTC saklanır; rapor günleri İstanbul yerel günüdür (sabit UTC+3, V005
    fn_istanbul_now ile aynı varsayım). "Yerel gün [from, to)" aralığı UTC'ye çevrilirken
    sütuna değil SABİTLERE işlem yapılır: created_at >= DATEADD(hour, -3, from). Böylece
    sorgu "sargable" kalır, yani Efe'nin V010'daki created_at indeksleri kullanılabilir.
    (Sütunu fonksiyona sokmak, ör. CAST(DATEADD(hour, 3, created_at) AS date), indeksi işe yaramaz kılar.)
  HATA KODLARI: 51007 yetki (raporları yalnızca ADMIN görür), 51010 geçersiz tarih/otel.
  BAĞLANTILAR
    - V008 fn_stay_bill: konaklama geliri ve vw_reservation_balance aynı formülü kullanır.
    - V010 (Efe): bu sorguların kullandığı indeksler ve ölçümleri.
    - Test: database/tests/11_reports_views.sql. Demo veri: seed/002_demo_data.sql.
    - Frontend 10. gün: yönetici "Raporlar" sayfası (grafikler yalnızca bu sayıları çizer).
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) vw_today_arrivals_departures — bugünün beklenen girişleri ve çıkışları
--    ARRIVAL  : bugün giriş günü olan CONFIRMED rezervasyonlar (henüz check-in yapılmamış).
--    DEPARTURE: bugün çıkış günü olan ve konaklaması hâlâ açık CHECKED_IN rezervasyonlar.
--    planned_at_utc: giriş 14.00 (= 11.00 UTC), çıkış 12.00 (= 09.00 UTC) yerel saattir.
--    UNION ALL: iki liste ayrı sorgulardır; UNION (ALL'suz) gereksiz yere tekrar ayıklama yapardı.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_today_arrivals_departures
AS
SELECT rt.hotel_id, r.id AS reservation_id, r.reservation_code, rm.room_number,
       CONCAT(g.first_name, N' ', g.last_name)                    AS booker_name,
       CAST('ARRIVAL' AS varchar(10))                              AS event_type,
       DATEADD(hour, 11, CAST(r.check_in_date AS datetime2(3)))    AS planned_at_utc,
       r.status                                                    AS reservation_status
FROM dbo.reservations AS r
JOIN dbo.rooms        AS rm ON rm.id = r.room_id
JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
JOIN dbo.guests       AS g  ON g.id  = r.booker_guest_id
WHERE r.status = 'CONFIRMED'
  AND r.check_in_date = CAST(dbo.fn_istanbul_now() AS date)
UNION ALL
SELECT rt.hotel_id, r.id, r.reservation_code, rm.room_number,
       CONCAT(g.first_name, N' ', g.last_name),
       CAST('DEPARTURE' AS varchar(10)),
       DATEADD(hour, 9, CAST(r.check_out_date AS datetime2(3))),
       r.status
FROM dbo.reservations AS r
JOIN dbo.rooms        AS rm ON rm.id = r.room_id
JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
JOIN dbo.guests       AS g  ON g.id  = r.booker_guest_id
JOIN dbo.stays        AS s  ON s.reservation_id = r.id AND s.actual_check_out_at IS NULL
WHERE r.status = 'CHECKED_IN'
  AND r.check_out_date = CAST(dbo.fn_istanbul_now() AS date);
GO

-------------------------------------------------------------------------------
-- 2) vw_room_operational_status — oda durumu ekranı (resepsiyon "Odalar" sayfası)
--    last_cleaned_at: yalnızca DONE işlerin en son completed_at'ı (sözleşme 7.17).
--    open_cleaning_*: odada açık (completed_at NULL) iş; V002'deki filtered unique index
--    UX_cleaning_tasks_open_room bir odada en fazla bir açık iş olmasını garanti eder, bu
--    yüzden LEFT JOIN satır çoğaltmaz. Hiç temizlenmemiş oda da LEFT/OUTER APPLY ile görünür.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_room_operational_status
AS
SELECT rt.hotel_id, rm.id AS room_id, rm.room_number, rm.floor_number,
       rt.name            AS room_type_name,
       rm.status          AS room_status,
       lc.last_cleaned_at,
       oc.id              AS open_cleaning_task_id,
       oc.status          AS open_cleaning_status,
       oc.assigned_staff_id
FROM dbo.rooms      AS rm
JOIN dbo.room_types AS rt ON rt.id = rm.room_type_id
OUTER APPLY (SELECT MAX(ct.completed_at) AS last_cleaned_at
             FROM dbo.cleaning_tasks AS ct
             WHERE ct.room_id = rm.id AND ct.status = 'DONE') AS lc
LEFT JOIN dbo.cleaning_tasks AS oc ON oc.room_id = rm.id AND oc.completed_at IS NULL;
GO

-------------------------------------------------------------------------------
-- 3) vw_reservation_balance — rezervasyon bakiyesi (konaklaması olmayanlar dahil)
--    fn_stay_bill (V008) yalnızca konaklaması olan rezervasyon içindir; bu view her
--    rezervasyon için aynı formülü uygular. Konaklama yoksa hizmet ve ek ücret 0'dır.
--    Her toplam ayrı CROSS APPLY'da: JOIN çarpılması olmaz.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_reservation_balance
AS
SELECT r.id AS reservation_id, r.reservation_code, r.status, rt.hotel_id,
       ra.room_amount, sv.services_amount, ad.adjustments_amount,
       ra.room_amount + sv.services_amount + ad.adjustments_amount                    AS total_amount,
       pa.net_paid_amount,
       ra.room_amount + sv.services_amount + ad.adjustments_amount - pa.net_paid_amount AS balance_amount
FROM dbo.reservations AS r
JOIN dbo.rooms        AS rm ON rm.id = r.room_id
JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
CROSS APPLY (SELECT ISNULL(SUM(rn.unit_price), 0) AS room_amount
             FROM dbo.reservation_nights rn WHERE rn.reservation_id = r.id) AS ra
CROSS APPLY (SELECT ISNULL(SUM(ss.quantity * ss.unit_price), 0) AS services_amount
             FROM dbo.stays s JOIN dbo.stay_services ss ON ss.stay_id = s.id
             WHERE s.reservation_id = r.id AND ss.status = 'ACTIVE') AS sv
CROSS APPLY (SELECT ISNULL(SUM(sa.amount), 0) AS adjustments_amount
             FROM dbo.stays s JOIN dbo.stay_adjustments sa ON sa.stay_id = s.id
             WHERE s.reservation_id = r.id) AS ad
CROSS APPLY (SELECT ISNULL(SUM(CASE WHEN p.entry_type = 'CHARGE' THEN p.amount ELSE -p.amount END), 0) AS net_paid_amount
             FROM dbo.payment_operations po JOIN dbo.payments p ON p.operation_id = po.id
             WHERE po.reservation_id = r.id) AS pa;
GO

-------------------------------------------------------------------------------
-- 4) vw_cleaning_durations — temizlik süresi raporu (yalnızca DONE işler)
--    wait_minutes : misafir çıktıktan (iş açıldıktan) temizliğe başlanana kadar.
--    work_minutes : temizliğin kendisi. started_at boşsa (doğrudan DONE) NULL.
--    total_minutes: oda satışa kapalı kaldığı süre (çıkış -> AVAILABLE).
--    V007 trigger'ı işi açarken created_at = check-out zamanı yazdığı için bu ölçüm anlamlıdır.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_cleaning_durations
AS
SELECT ct.id AS cleaning_task_id, rt.hotel_id, rm.room_number, ct.assigned_staff_id,
       CONCAT(st.first_name, N' ', st.last_name)                    AS assigned_staff_name,
       ct.created_at, ct.started_at, ct.completed_at,
       DATEDIFF(minute, ct.created_at, ct.started_at)               AS wait_minutes,
       DATEDIFF(minute, ct.started_at, ct.completed_at)             AS work_minutes,
       DATEDIFF(minute, ct.created_at, ct.completed_at)             AS total_minutes
FROM dbo.cleaning_tasks AS ct
JOIN dbo.rooms          AS rm ON rm.id = ct.room_id
JOIN dbo.room_types     AS rt ON rt.id = rm.room_type_id
LEFT JOIN dbo.staff     AS st ON st.id = ct.assigned_staff_id
WHERE ct.status = 'DONE';
GO

-------------------------------------------------------------------------------
-- 5) fn_report_period — dönem raporu (tek satır). @HotelId NULL = dört otelin toplamı.
--    Dönem [@FromDate, @ToDate) yerel günlerdir (bitiş günü HARİÇ).
--    capacity_room_nights : her gece, açılmış (opened_on <= gece) oda sayısının toplamı.
--                           Bakımdaki oda da sayılır: bugünkü oda durumu geçmiş raporu değiştirmesin.
--    occupied_room_nights : gerçek check-in ile check-out arasındaki geceler (çıkış günü hariç).
--                           Açık konaklama bugüne kadar (en çok planlanan son gece) sayılır.
--                           Erken çıkanın kullanılmayan geceleri dolu sayılmaz. DISTINCT oda+gece.
--    occupancy_pct        : dolu / kapasite x 100, 2 basamak; kapasite 0 ise 0.
--    net_collection       : dönemde gerçekleşen CHARGE - REFUND (nakit akışı; iade yapıldığı gün düşer).
--    stay_revenue         : dönemde check-out olmuş tamamlanmış konaklamaların hesap toplamı (fn_stay_bill).
--    cancellation_pct     : girişi dönemde olan (PENDING/EXPIRED hariç) rezervasyonlardan iptal oranı.
--                           NO_SHOW iptal değildir, ayrı sayılır.
--    Neden net tahsilat ile konaklama geliri ayrı? Biri paranın kasaya girdiği gün, diğeri
--    hizmetin verildiği dönemdir; ön ödeme ve iadeler yüzünden aynı ay için farklı çıkar.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_report_period(@HotelId int, @FromDate date, @ToDate date)
RETURNS TABLE
AS
RETURN
WITH
-- Yerel gün sınırlarının UTC karşılığı (sütun değil sabit dönüştürülür -> indeks kullanılabilir).
bounds AS (
    SELECT DATEADD(hour, -3, CAST(@FromDate AS datetime2(3))) AS from_utc,
           DATEADD(hour, -3, CAST(@ToDate   AS datetime2(3))) AS to_utc,
           CAST(dbo.fn_istanbul_now() AS date)                AS today),
cap AS (
    SELECT COUNT(*) AS capacity_room_nights
    FROM dbo.calendar_dates AS c
    JOIN dbo.rooms      AS rm ON rm.opened_on <= c.calendar_date
    JOIN dbo.room_types AS rt ON rt.id = rm.room_type_id
    WHERE c.calendar_date >= @FromDate AND c.calendar_date < @ToDate
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)),
occ AS (
    SELECT COUNT(*) AS occupied_room_nights
    FROM (SELECT DISTINCT r.room_id, c.calendar_date
          FROM dbo.stays        AS s
          JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
          JOIN dbo.rooms        AS rm ON rm.id = r.room_id
          JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
          CROSS JOIN bounds     AS b
          -- Dolu gece aralığı: [yerel giriş günü, bitiş). Bitiş: kapalıysa yerel çıkış günü;
          -- açıksa yarın (bugün dahil) ama planlanan çıkış gününü geçmez (LEAST, SQL Server 2022).
          JOIN dbo.calendar_dates AS c
               ON c.calendar_date >= CAST(DATEADD(hour, 3, s.actual_check_in_at) AS date)
              AND c.calendar_date <  CASE WHEN s.actual_check_out_at IS NOT NULL
                                          THEN CAST(DATEADD(hour, 3, s.actual_check_out_at) AS date)
                                          ELSE LEAST(DATEADD(day, 1, b.today), r.check_out_date) END
          WHERE c.calendar_date >= @FromDate AND c.calendar_date < @ToDate
            AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)) AS x),
col AS (
    SELECT ISNULL(SUM(CASE WHEN p.entry_type = 'CHARGE' THEN p.amount ELSE -p.amount END), 0) AS net_collection
    FROM dbo.payments           AS p
    JOIN dbo.payment_operations AS po ON po.id = p.operation_id
    JOIN dbo.reservations       AS r  ON r.id  = po.reservation_id
    JOIN dbo.rooms              AS rm ON rm.id = r.room_id
    JOIN dbo.room_types         AS rt ON rt.id = rm.room_type_id
    CROSS JOIN bounds           AS b
    WHERE p.created_at >= b.from_utc AND p.created_at < b.to_utc
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)),
rev AS (
    SELECT ISNULL(SUM(bill.total_amount), 0) AS stay_revenue
    FROM dbo.stays        AS s
    JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
    JOIN dbo.rooms        AS rm ON rm.id = r.room_id
    JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
    CROSS JOIN bounds     AS b
    CROSS APPLY dbo.fn_stay_bill(s.id) AS bill
    WHERE r.status = 'COMPLETED'
      AND s.actual_check_out_at >= b.from_utc AND s.actual_check_out_at < b.to_utc
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)),
can AS (
    SELECT COUNT(*)                                                   AS cohort_count,
           ISNULL(SUM(CASE WHEN r.status = 'CANCELLED' THEN 1 ELSE 0 END), 0) AS cancelled_count,
           ISNULL(SUM(CASE WHEN r.status = 'NO_SHOW'   THEN 1 ELSE 0 END), 0) AS no_show_count
    FROM dbo.reservations AS r
    JOIN dbo.rooms        AS rm ON rm.id = r.room_id
    JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
    WHERE r.check_in_date >= @FromDate AND r.check_in_date < @ToDate
      AND r.status NOT IN ('PENDING', 'EXPIRED')          -- hiç kesinleşmemiş blokajlar kohorta girmez
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId))
SELECT cap.capacity_room_nights,
       occ.occupied_room_nights,
       CAST(CASE WHEN cap.capacity_room_nights = 0 THEN 0
                 ELSE ROUND(100.0 * occ.occupied_room_nights / cap.capacity_room_nights, 2) END AS decimal(5,2)) AS occupancy_pct,
       col.net_collection,
       rev.stay_revenue,
       can.cohort_count,
       can.cancelled_count,
       can.no_show_count,
       CAST(CASE WHEN can.cohort_count = 0 THEN 0
                 ELSE ROUND(100.0 * can.cancelled_count / can.cohort_count, 2) END AS decimal(5,2))               AS cancellation_pct
FROM cap CROSS JOIN occ CROSS JOIN col CROSS JOIN rev CROSS JOIN can;
GO

-------------------------------------------------------------------------------
-- 6) fn_report_room_type_collection — "Oda tipine göre net tahsilat"
--    Dönemdeki ödeme hareketleri, rezervasyonun oda tipine göre gruplanır; ek hizmet ödemeleri
--    de o rezervasyonun tipine yazılır (sözleşme bölüm 10). Ödemesi olmayan tip listede yer almaz.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_report_room_type_collection(@HotelId int, @FromDate date, @ToDate date)
RETURNS TABLE
AS
RETURN
    SELECT rt.hotel_id, rt.id AS room_type_id, rt.code AS room_type_code, rt.name AS room_type_name,
           SUM(CASE WHEN p.entry_type = 'CHARGE' THEN p.amount ELSE -p.amount END) AS net_collection
    FROM dbo.payments           AS p
    JOIN dbo.payment_operations AS po ON po.id = p.operation_id
    JOIN dbo.reservations       AS r  ON r.id  = po.reservation_id
    JOIN dbo.rooms              AS rm ON rm.id = r.room_id
    JOIN dbo.room_types         AS rt ON rt.id = rm.room_type_id
    WHERE p.created_at >= DATEADD(hour, -3, CAST(@FromDate AS datetime2(3)))
      AND p.created_at <  DATEADD(hour, -3, CAST(@ToDate   AS datetime2(3)))
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)
    GROUP BY rt.hotel_id, rt.id, rt.code, rt.name;
GO

-------------------------------------------------------------------------------
-- 7) fn_report_top_services — en çok kullanılan hizmetler
--    Dönemde served_at'ı olan ACTIVE tüketimler (VOID'ler sayılmaz). Tutar işlem anındaki
--    birim fiyatla (snapshot). Sıralamayı çağıran yapar (TVF içinde ORDER BY anlamsızdır):
--    ORDER BY total_quantity DESC, service_code.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_report_top_services(@HotelId int, @FromDate date, @ToDate date)
RETURNS TABLE
AS
RETURN
    SELECT es.hotel_id, es.code AS service_code, es.name AS service_name,
           SUM(ss.quantity)                 AS total_quantity,
           SUM(ss.quantity * ss.unit_price) AS total_amount
    FROM dbo.stay_services  AS ss
    JOIN dbo.extra_services AS es ON es.id = ss.extra_service_id
    WHERE ss.status = 'ACTIVE'
      AND ss.served_at >= DATEADD(hour, -3, CAST(@FromDate AS datetime2(3)))
      AND ss.served_at <  DATEADD(hour, -3, CAST(@ToDate   AS datetime2(3)))
      AND (@HotelId IS NULL OR es.hotel_id = @HotelId)
    GROUP BY es.hotel_id, es.code, es.name;
GO

-------------------------------------------------------------------------------
-- Ortak yetki: raporları yalnızca aktif ADMIN (personel kaydı da aktif) görür.
-- Resepsiyon ve misafir 51007 alır (sözleşme bölüm 4 yetki tablosu: "Gelir/doluluk raporları").
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_is_report_admin(@ActorUserId int)
RETURNS bit
AS
BEGIN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM dbo.users u JOIN dbo.staff s ON s.id = u.staff_id
                             WHERE u.id = @ActorUserId AND u.role = 'ADMIN'
                               AND u.is_active = 1 AND s.is_active = 1)
                THEN 1 ELSE 0 END;
END;
GO

-------------------------------------------------------------------------------
-- 8) usp_report_period — dönem raporu ekranı
--    Sonuç kümeleri: (1) özet satırı, (2) oda tipine göre net tahsilat, (3) en çok kullanılan hizmetler.
--    Doğrulama: tarih boş olamaz, başlangıç < bitiş, en fazla 366 gün, otel varsa geçerli olmalı.
--    Okuma işlemidir; transaction açmaz.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_report_period
    @ActorUserId int,
    @HotelId     int = NULL,
    @FromDate    date,
    @ToDate      date
AS
BEGIN
    SET NOCOUNT ON;

    IF dbo.fn_is_report_admin(@ActorUserId) = 0
        THROW 51007, N'Raporları yalnızca yönetici görebilir.', 1;
    IF @FromDate IS NULL OR @ToDate IS NULL OR @FromDate >= @ToDate
        THROW 51010, N'Geçersiz tarih aralığı (başlangıç bitişten önce olmalı).', 1;
    IF DATEDIFF(day, @FromDate, @ToDate) > 366
        THROW 51010, N'Rapor aralığı en fazla 366 gün olabilir.', 1;
    IF @HotelId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.hotels WHERE id = @HotelId)
        THROW 51010, N'Otel bulunamadı.', 1;

    SELECT @HotelId AS hotel_id, @FromDate AS from_date, @ToDate AS to_date, rp.*
    FROM dbo.fn_report_period(@HotelId, @FromDate, @ToDate) AS rp;

    SELECT * FROM dbo.fn_report_room_type_collection(@HotelId, @FromDate, @ToDate)
    ORDER BY net_collection DESC, room_type_code;

    SELECT * FROM dbo.fn_report_top_services(@HotelId, @FromDate, @ToDate)
    ORDER BY total_quantity DESC, service_code;
END;
GO

-------------------------------------------------------------------------------
-- 9) usp_report_monthly — aylık rapor (12 satır; grafik verisi)
--    GENERATE_SERIES(1, 12) (SQL Server 2022) ayları üretir; her ay için fn_report_period
--    CROSS APPLY ile çağrılır. Yani aylık rapor dönem raporuyla AYNI formüldür, ayrı yazılmadı.
--    Yıl, takvim tablosunun aralığında olmalı (V001: 2025–2031).
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_report_monthly
    @ActorUserId int,
    @HotelId     int = NULL,
    @Year        int
AS
BEGIN
    SET NOCOUNT ON;

    IF dbo.fn_is_report_admin(@ActorUserId) = 0
        THROW 51007, N'Raporları yalnızca yönetici görebilir.', 1;
    IF @Year IS NULL OR @Year < 2025 OR @Year > 2031
        THROW 51010, N'Yıl 2025–2031 arasında olmalı.', 1;
    IF @HotelId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.hotels WHERE id = @HotelId)
        THROW 51010, N'Otel bulunamadı.', 1;

    SELECT m.value AS month_no, d.month_start, rp.*
    FROM GENERATE_SERIES(1, 12) AS m
    CROSS APPLY (SELECT DATEFROMPARTS(@Year, m.value, 1) AS month_start) AS d
    CROSS APPLY dbo.fn_report_period(@HotelId, d.month_start, DATEADD(month, 1, d.month_start)) AS rp
    ORDER BY m.value;
END;
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V009', N'V009__reporting_views.sql');
COMMIT TRANSACTION;
GO

-- ----- database/migrations/V010__performance_indexes.sql -----
SET XACT_ABORT ON;
BEGIN TRANSACTION;
GO
/*
================================================================================
  V010__performance_indexes.sql — PERFORMANS (ARAMA) İNDEKSLERİ
================================================================================
  NE YAPAR?
    Sık çalışan sorguların (müsaitlik, misafir geçmişi, süresi dolan blokajlar, raporlar,
    oda/temizlik ekranları, e-posta kuyruğu) tabloyu baştan sona taramasını (scan) önleyen
    NON-UNIQUE indeksleri ekler. Doğruluk sağlayan PK/UNIQUE indeksler V001/V002'de zaten var;
    burada yalnızca HIZ için olanlar var (docs/project-contract.md bölüm 8.4).
  İNDEKS NEDİR? (sözlü sınav için kısa cevap)
    Kitabın sonundaki "dizin" gibi: anahtar sütuna göre SIRALI bir B-ağacı. SQL Server aranan
    değeri ağaçta birkaç sayfa okuyarak bulur (seek); indeks yoksa tüm sayfaları okur (scan).
    Bedeli: her INSERT/UPDATE/DELETE indeksleri de günceller ve disk alanı harcar. Bu yüzden
    "her sütuna indeks" değil, gerçekten kullanılan sorgulara göre seçildi.
  TERİMLER
    - Anahtar sütunlar (parantez içi): sıralama ve arama bunlara göre; SOLDAN SAĞA önemlidir.
      (room_id, check_in_date) indeksi "room_id = 5" aramasında işe yarar, yalnızca
      "check_in_date = ..." aramasında yaramaz.
    - INCLUDE: yaprak düzeyine eklenen ama sıralamaya katılmayan sütunlar. Sorgunun ihtiyaç
      duyduğu her sütun indekste varsa tabloya geri dönülmez ("covering index", key lookup yok).
    - Filtered index (WHERE ...): yalnızca koşulu sağlayan satırları içerir; küçük ve ucuzdur.
      IX_reservations_expiry yalnızca PENDING satırları tutar (tablonun çok küçük bir kısmı).
    - DESC: en yeni kayıtlar önce isteniyorsa sıralama maliyeti kalkar.
  ÖLÇÜM
    database/benchmark/index_comparison.sql: ayrı AnadoluHotelsBenchmark veritabanında 60.000
    satırlık sentetik tabloda, indeks yokken ve varken 1 ısınma + 5 ölçüm; medyan mantıksal
    okuma, CPU ve süre. Sonuçlar ve yorum: docs/index-benchmark.md. CI her PR'da yeniden ölçer.
  BAĞLANTILAR
    - V005/V006: usp_find_available_rooms, usp_create_reservation_hold, usp_expire_reservations.
    - V009 (Alp): fn_report_period ve view'lar (sargable tarih filtreleri bu indeksleri kullanır).
    - Test: database/tests/12_indexes.sql (indekslerin varlığı ve anahtar sırası).
================================================================================
*/

-- 1) Müsaitlik / çakışma: "bu odanın bu tarihlerle kesişen rezervasyonu var mı?"
--    room_id eşitlik, tarih aralık koşulu: eşitlik sütunu ÖNCE gelir. status ve hold_expires_at
--    INCLUDE: aktif mi, süresi dolmuş mu kontrolü tabloya dönmeden yapılır.
CREATE NONCLUSTERED INDEX IX_reservations_room_dates
    ON dbo.reservations (room_id, check_in_date, check_out_date)
    INCLUDE (status, hold_expires_at);
GO

-- 2) Misafirin rezervasyon geçmişi ("Rezervasyonlarım" ekranı): en yeni önce.
CREATE NONCLUSTERED INDEX IX_reservations_booker_created
    ON dbo.reservations (booker_guest_id, created_at DESC)
    INCLUDE (status, check_in_date, check_out_date, room_id);
GO

-- 3) Süresi dolan blokajlar (usp_expire_reservations, her dakika çalışacak job):
--    yalnızca PENDING satırlar indekste -> tablo büyüse de indeks küçük kalır.
CREATE NONCLUSTERED INDEX IX_reservations_expiry
    ON dbo.reservations (hold_expires_at)
    INCLUDE (room_id)
    WHERE status = 'PENDING';
GO

-- 4) Giriş tarihine göre: bugünkü girişler view'u (V009) ve iptal oranı kohortu.
CREATE NONCLUSTERED INDEX IX_reservations_check_in
    ON dbo.reservations (check_in_date)
    INCLUDE (room_id, status, booker_guest_id);
GO

-- 5) Misafir e-postayla arama (resepsiyon "misafir bul"). E-posta UNIQUE değildir
--    (aile üyeleri ortak e-posta kullanabilir), bu yüzden normal indeks.
CREATE NONCLUSTERED INDEX IX_guests_email
    ON dbo.guests (email);
GO

-- 6) Oda numarasıyla arama; otel filtresi room_types JOIN'iyle gelir.
--    UQ_rooms_type_number (room_type_id, room_number) numara ile tek başına aramada işe yaramaz.
CREATE NONCLUSTERED INDEX IX_rooms_number
    ON dbo.rooms (room_number)
    INCLUDE (room_type_id, status);
GO

-- 7) Gece fiyatı (fn_night_prices): oda tipinin o geceyi kapsayan sezonu.
CREATE NONCLUSTERED INDEX IX_season_prices_type_dates
    ON dbo.season_prices (room_type_id, start_date, end_date)
    INCLUDE (nightly_price, is_active);
GO

-- 8) Bakiye: bir işlemin ödemeleri (fn_stay_bill, vw_reservation_balance).
--    payments.operation_id bir yabancı anahtar; SQL Server FK'lere otomatik indeks AÇMAZ.
CREATE NONCLUSTERED INDEX IX_payments_operation_date
    ON dbo.payments (operation_id, created_at)
    INCLUDE (amount, entry_type);
GO

-- 9) Raporlar: dönemdeki ödeme hareketleri (fn_report_period "net tahsilat",
--    fn_report_room_type_collection). V009'daki tarih filtresi sargable yazıldığı için seek yapılır.
CREATE NONCLUSTERED INDEX IX_payments_created_at
    ON dbo.payments (created_at)
    INCLUDE (operation_id, amount, entry_type);
GO

-- 10) Açık konaklamalar ve dönemde çıkış yapanlar (konaklama geliri raporu).
CREATE NONCLUSTERED INDEX IX_stays_checkout
    ON dbo.stays (actual_check_out_at)
    INCLUDE (reservation_id, actual_check_in_at);
GO

-- 11) Konaklamanın hizmetleri (hesap): stay_services.stay_id FK'si için.
CREATE NONCLUSTERED INDEX IX_stay_services_stay
    ON dbo.stay_services (stay_id)
    INCLUDE (status, quantity, unit_price, extra_service_id, served_at);
GO

-- 12) Odanın son temizliği (vw_room_operational_status: MAX(completed_at)).
CREATE NONCLUSTERED INDEX IX_cleaning_room_completed
    ON dbo.cleaning_tasks (room_id, completed_at DESC)
    INCLUDE (status);
GO

-- 13) E-posta kuyruğu: "gönderilecek sıradaki işler" (status = PENDING, zamanı gelmiş).
CREATE NONCLUSTERED INDEX IX_outbox_pending
    ON dbo.email_outbox (status, next_attempt_at);
GO

-- 14) İşlem geçmişi ekranı: bir kaydın (rezervasyon/ödeme) audit satırları, en yeni önce.
CREATE NONCLUSTERED INDEX IX_audit_logs_record
    ON dbo.audit_logs (table_name, record_id, occurred_at DESC)
    INCLUDE (action, actor_user_id, source);
GO
GO
INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('V010', N'V010__performance_indexes.sql');
COMMIT TRANSACTION;
GO

-- ----- database/seed/001_catalog.sql -----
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
GO

-- ----- database/seed/002_demo_data.sql -----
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
GO
