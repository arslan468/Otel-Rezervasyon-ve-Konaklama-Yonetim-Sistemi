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
