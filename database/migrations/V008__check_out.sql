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
