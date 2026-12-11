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
