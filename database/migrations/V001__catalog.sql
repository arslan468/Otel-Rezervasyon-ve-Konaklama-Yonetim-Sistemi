/*
  V001__catalog.sql — katalog ve kimlik tabloları (sözleşme bölüm 7.1–7.9, 7.14, 7.16)

  PDF tablo eşlemesi:
    OdaTipi -> room_types, Oda -> rooms, SezonFiyati -> season_prices, Misafir -> guests,
    Personel -> staff, Kullanici -> users, EkHizmet -> extra_services
  Ek tablolar: hotels (çoklu otel), amenities/hotel_amenities, payment_methods, calendar_dates.
  hotel_images bu sürümde yok (docs/decisions.md, 2026-12-07).

  Ortak kurallar: dbo, çoğul snake_case, int identity PK, açık adlı FK (NO ACTION),
  para decimal(12,2), olay zamanı datetime2(3) UTC, is_active bit DEFAULT 1, row_version rowversion.
*/

-- ============================================================================
-- hotels — Otel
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
-- room_types — OdaTipi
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
    CONSTRAINT UQ_room_types_hotel_code UNIQUE (hotel_id, code),
    CONSTRAINT CK_room_types_code CHECK (code IN ('STANDARD', 'DELUXE', 'SUITE')),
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
    CONSTRAINT CK_season_prices_dates CHECK (start_date < end_date),
    CONSTRAINT CK_season_prices_price CHECK (nightly_price > 0)
);
GO

-- ============================================================================
-- guests — Misafir (hiçbir otelin malı değildir; otele rezervasyonla bağlanır)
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
    CONSTRAINT UQ_guests_document UNIQUE (document_type, document_country, document_number),
    CONSTRAINT CK_guests_document_type CHECK (document_type IN ('NATIONAL_ID', 'PASSPORT')),
    CONSTRAINT CK_guests_document_country CHECK (document_country = UPPER(document_country)),
    CONSTRAINT CK_guests_birth_date CHECK (birth_date >= '1900-01-01')
);
GO

-- ============================================================================
-- staff — Personel; yalnızca global MANAGER'da hotel_id NULL olabilir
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
    CONSTRAINT CK_staff_hotel_required CHECK (job_title = 'MANAGER' OR hotel_id IS NOT NULL)
);
GO

-- ============================================================================
-- users — Kullanici; GUEST yalnızca guest_id, RECEPTION/ADMIN yalnızca staff_id taşır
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
    CONSTRAINT CK_users_role_link CHECK (
        (role = 'GUEST' AND guest_id IS NOT NULL AND staff_id IS NULL)
        OR (role IN ('RECEPTION', 'ADMIN') AND staff_id IS NOT NULL AND guest_id IS NULL)),
    CONSTRAINT CK_users_email_trimmed CHECK (email = LTRIM(RTRIM(email)) AND email LIKE '%_@_%')
);
GO
CREATE UNIQUE INDEX UX_users_guest ON dbo.users(guest_id) WHERE guest_id IS NOT NULL;
CREATE UNIQUE INDEX UX_users_staff ON dbo.users(staff_id) WHERE staff_id IS NOT NULL;
GO

-- ============================================================================
-- extra_services — EkHizmet (otel bazlı katalog)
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
-- ============================================================================
CREATE TABLE dbo.calendar_dates (
    calendar_date date NOT NULL CONSTRAINT PK_calendar_dates PRIMARY KEY
);
GO
INSERT INTO dbo.calendar_dates (calendar_date)
SELECT DATEADD(day, s.value, CAST('2025-01-01' AS date))
FROM GENERATE_SERIES(0, DATEDIFF(day, '2025-01-01', '2031-12-31')) AS s;
GO
