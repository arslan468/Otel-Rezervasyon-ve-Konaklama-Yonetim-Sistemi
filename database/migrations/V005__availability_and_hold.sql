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
