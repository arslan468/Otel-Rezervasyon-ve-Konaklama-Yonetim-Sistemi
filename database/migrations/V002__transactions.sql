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
