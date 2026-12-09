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
