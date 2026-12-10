/*
================================================================================
  07_payment_cancel_expire.sql — ÖDEME, İPTAL, SÜRE DOLUMU VE NO-SHOW TESTİ
================================================================================
  NE TEST EDİLİR? (V006)
    Ödeme : tek ve bölünmüş ödeme -> CONFIRMED + ödeme satırları + e-posta kuyruğu;
            aynı ödeme iki kez -> tek tahsilat (idempotent); yanlış tutar 51004;
            bilinmeyen yöntem / bozuk JSON 51010; süresi dolmuş 51002; başkasının rezervasyonu 51007.
    İptal : PENDING iadesiz; girişe 24 saatten fazla varken %50 iade; bölünmüş ödemede orantılı
            iade ve kuruş farkının son satıra eklenmesi; 24 saatten az kala iade yok;
            ikinci iptal ikinci iade üretmez; check-in yapılmış rezervasyon iptal edilemez 51003;
            iptalde oda kilitleri boşalır.
    Süre  : @NowUtc ileri alınınca PENDING -> EXPIRED ve kilitler silinir; süresi dolmamış dokunulmaz.
    No-show: zamanı gelmişse personel NO_SHOW yapar; erken 51003; misafir yapamaz 51007; PENDING 51003.
  TARİHLER: "bugün"e (@d, İstanbul) göre göreli. Geçmiş tarihli rezervasyon gerekirse (no-show)
  önce bugüne hold + ödeme yapılır, sonra tarih geçmişe UPDATE edilir (V003 CONFIRMED'da izin verir).
  BAĞLANTI: V006__payment_cancel_expire.sql, scripts/migrate.py test, CI.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT OFF;

-- @pre: her vakanın başında d+3..d+5 (2 gece x 1000 = 2000 TL) PENDING rezervasyon kurar, id'si @id.
DECLARE @pre nvarchar(400) = N'DECLARE @id int, @code varchar(20), @amt decimal(12,2), @refund decimal(12,2), @n int;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d3, @d5, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT; ';
DECLARE @card nvarchar(100) = N'N''[{"methodCode":"TST_CARD","amount":"2000.00"}]''';
DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max), expected int NULL);
INSERT INTO @cases VALUES
 -- Ödeme
 (N'tek ödeme onaylar',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    IF (SELECT status FROM dbo.reservations WHERE id=@id) <> ''CONFIRMED'' THROW 50000, N''CONFIRMED olmalı'', 1;
    IF (SELECT COUNT(*) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id WHERE o.reservation_id=@id) <> 1 THROW 50000, N''1 ödeme satırı olmalı'', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.email_outbox WHERE reservation_id=@id AND recipient_email=N''ada@test.local'') THROW 50000, N''onay e-postası kuyrukta olmalı'', 1;', NULL),
 (N'bölünmüş ödeme',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"1200.00"},{"methodCode":"TST_CASH","amount":"800.00"}]'';
    IF (SELECT COUNT(*) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id WHERE o.reservation_id=@id) <> 2 THROW 50000, N''2 ödeme satırı olmalı'', 1;', NULL),
 (N'aynı ödeme iki kez = tek tahsilat',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    IF (SELECT SUM(p.amount) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id WHERE o.reservation_id=@id) <> 2000 THROW 50000, N''tek tahsilat olmalı'', 1;', NULL),
 (N'yanlış tutar',          @pre + N'EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"1999.99"}]'';', 51004),
 (N'bilinmeyen yöntem',     @pre + N'EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"BITCOIN","amount":"2000.00"}]'';', 51010),
 (N'bozuk JSON',            @pre + N'EXEC dbo.usp_pay_reservation @u, @id, N''{methodCode:'';', 51010),
 (N'süresi dolmuş ödeme',
  @pre + N'UPDATE dbo.reservations SET hold_expires_at=DATEADD(second,-1,SYSUTCDATETIME()) WHERE id=@id;
    EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';', 51002),
 (N'başkasının rezervasyonunu ödeme', @pre + N'EXEC dbo.usp_pay_reservation @u2, @id, ' + @card + N';', 51007),
 (N'resepsiyon ödemeyi alır',
  @pre + N'EXEC dbo.usp_pay_reservation @recU, @id, ' + @card + N';
    IF (SELECT p.received_by_staff_id FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id WHERE o.reservation_id=@id) IS NULL
        THROW 50000, N''ödemeyi alan personel yazılmalı'', 1;', NULL),

 -- İptal
 (N'PENDING iptali iadesiz, kilitler boşalır',
  @pre + N'EXEC dbo.usp_cancel_reservation @u, @id, N''Plan değişti'', @refund OUTPUT;
    IF @refund <> 0 THROW 50000, N''iade 0 olmalı'', 1;
    IF (SELECT status FROM dbo.reservations WHERE id=@id) <> ''CANCELLED'' THROW 50000, N''CANCELLED olmalı'', 1;
    IF EXISTS (SELECT 1 FROM dbo.room_night_locks WHERE reservation_id=@id) THROW 50000, N''kilit kalmamalı'', 1;', NULL),
 (N'24 saatten fazla: %50 iade',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    EXEC dbo.usp_cancel_reservation @u, @id, N''Plan değişti'', @refund OUTPUT;
    IF @refund <> 1000 THROW 50000, N''iade 1000 olmalı'', 1;
    IF (SELECT SUM(p.amount) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id
        WHERE o.reservation_id=@id AND p.entry_type=''REFUND'') <> 1000 THROW 50000, N''iade satırı toplamı 1000 olmalı'', 1;
    IF EXISTS (SELECT 1 FROM dbo.room_night_locks WHERE reservation_id=@id) THROW 50000, N''kilit kalmamalı'', 1;', NULL),
 (N'bölünmüş ödemede orantılı iade',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"1200.00"},{"methodCode":"TST_CASH","amount":"800.00"}]'';
    EXEC dbo.usp_cancel_reservation @u, @id, N''Plan değişti'', @refund OUTPUT;
    -- 1200 ve 800 tahsilatın yarısı: 600 ve 400, her biri kendi asıl ödemesine bağlı
    IF NOT EXISTS (SELECT 1 FROM dbo.payments r JOIN dbo.payments o ON o.id=r.original_payment_id WHERE o.amount=1200 AND r.amount=600)
       OR NOT EXISTS (SELECT 1 FROM dbo.payments r JOIN dbo.payments o ON o.id=r.original_payment_id WHERE o.amount=800 AND r.amount=400)
        THROW 50000, N''iade 600/400 dağılmalı'', 1;', NULL),
 (N'kuruş farkı son satıra',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"666.67"},{"methodCode":"TST_CASH","amount":"666.67"},{"methodCode":"TST_CARD","amount":"666.66"}]'';
    EXEC dbo.usp_cancel_reservation @u, @id, N''Plan değişti'', @refund OUTPUT;
    IF (SELECT SUM(p.amount) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id
        WHERE o.reservation_id=@id AND p.entry_type=''REFUND'') <> 1000.00 THROW 50000, N''iade toplamı tam 1000.00 olmalı'', 1;', NULL),
 (N'24 saatten az: iade yok',
  N'DECLARE @id int, @code varchar(20), @amt decimal(12,2), @refund decimal(12,2);
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d0, @d1, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"1000.00"}]'';
    EXEC dbo.usp_cancel_reservation @u, @id, N''Son dakika'', @refund OUTPUT;
    IF @refund <> 0 THROW 50000, N''iade 0 olmalı'', 1;
    IF (SELECT status FROM dbo.reservations WHERE id=@id) <> ''CANCELLED'' THROW 50000, N''CANCELLED olmalı'', 1;', NULL),
 (N'ikinci iptal ikinci iade üretmez',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    EXEC dbo.usp_cancel_reservation @u, @id, N''Plan değişti'', @refund OUTPUT;
    EXEC dbo.usp_cancel_reservation @u, @id, N''Tekrar'', @refund OUTPUT;
    IF @refund <> 1000 THROW 50000, N''ikinci çağrı ilk iadeyi döndürmeli'', 1;
    IF (SELECT COUNT(*) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id
        WHERE o.reservation_id=@id AND p.entry_type=''REFUND'') <> 1 THROW 50000, N''tek iade satırı olmalı'', 1;', NULL),
 (N'check-in yapılmışsa iptal yok',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    UPDATE dbo.reservations SET status=''CHECKED_IN'' WHERE id=@id;
    EXEC dbo.usp_cancel_reservation @u, @id, N''x'', @refund OUTPUT;', 51003),
 (N'gerekçesiz iptal',        @pre + N'EXEC dbo.usp_cancel_reservation @u, @id, N'' '', @refund OUTPUT;', 51010),

 -- Süre dolumu
 (N'31 dakika sonra EXPIRED',
  @pre + N'DECLARE @later datetime2(3) = DATEADD(minute,31,SYSUTCDATETIME());
    EXEC dbo.usp_expire_reservations @later, @n OUTPUT;
    IF @n < 1 OR (SELECT status FROM dbo.reservations WHERE id=@id) <> ''EXPIRED'' THROW 50000, N''EXPIRED olmalı'', 1;
    IF EXISTS (SELECT 1 FROM dbo.room_night_locks WHERE reservation_id=@id) THROW 50000, N''kilit kalmamalı'', 1;', NULL),
 (N'süresi dolmamış PENDING kalır',
  @pre + N'EXEC dbo.usp_expire_reservations NULL, @n OUTPUT;
    IF (SELECT status FROM dbo.reservations WHERE id=@id) <> ''PENDING'' THROW 50000, N''PENDING kalmalı'', 1;', NULL),

 -- Gelmedi (no-show)
 (N'zamanı geçmiş: personel NO_SHOW yapar',
  N'DECLARE @id int, @code varchar(20), @amt decimal(12,2);
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d0, @d1, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"1000.00"}]'';
    -- girişi 3 gün öncesine çek: ertesi gün 14.00 çoktan geçti
    UPDATE dbo.reservations SET check_in_date=DATEADD(day,-3,@d0), check_out_date=DATEADD(day,-2,@d0) WHERE id=@id;
    EXEC dbo.usp_mark_no_show @recU, @id, N''Misafir gelmedi'';
    IF (SELECT status FROM dbo.reservations WHERE id=@id) <> ''NO_SHOW'' THROW 50000, N''NO_SHOW olmalı'', 1;
    IF EXISTS (SELECT 1 FROM dbo.room_night_locks WHERE reservation_id=@id) THROW 50000, N''kilit kalmamalı'', 1;', NULL),
 (N'erken no-show',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    EXEC dbo.usp_mark_no_show @recU, @id, N''x'';', 51003),
 (N'misafir no-show yapamaz',
  @pre + N'EXEC dbo.usp_pay_reservation @u, @id, ' + @card + N';
    EXEC dbo.usp_mark_no_show @u, @id, N''x'';', 51007),
 (N'PENDING no-show olamaz',  @pre + N'EXEC dbo.usp_mark_no_show @recU, @id, N''x'';', 51003);

DECLARE @name nvarchar(100), @sql nvarchar(max), @expected int, @got int, @gotMsg nvarchar(400),
        @failures nvarchar(max) = N'', @count int = 0;
DECLARE @d date = CAST(dbo.fn_istanbul_now() AS date);
DECLARE @h int, @t int, @g int, @u int, @g2 int, @u2 int, @s int, @recU int;

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql, expected FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql, @expected;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @count += 1;
    BEGIN TRANSACTION;

    -- Taban veri: otel, oda tipi (temel 1000, sezon yok), 2 oda, 2 misafir, resepsiyon, 2 ödeme yöntemi.
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'STANDARD',N'Standart',2,N'x',1000);
    SET @t = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t,'101',1,'2026-01-01'),(@t,'102',1,'2026-01-01');
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
        VALUES (N'Ada',N'Test','PASSPORT','DE',N'P701','1990-01-01',N'ada@test.local');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'ada@test.local','h','GUEST',@g);
    SET @u = SCOPE_IDENTITY();
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date)
        VALUES (N'Ege',N'Test','PASSPORT','DE',N'P702','1991-01-01');
    SET @g2 = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'ege@test.local','h','GUEST',@g2);
    SET @u2 = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'R',N'S','RECEPTION','2026-01-01');
    SET @s = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'rec7@test.local','h','RECEPTION',@s);
    SET @recU = SCOPE_IDENTITY();
    INSERT dbo.payment_methods(code,name) VALUES ('TST_CARD',N'Test kart'),('TST_CASH',N'Test nakit');

    SET @got = NULL; SET @gotMsg = NULL;
    BEGIN TRY
        DECLARE @d0 date = @d, @d1 date = DATEADD(day,1,@d), @d3 date = DATEADD(day,3,@d), @d5 date = DATEADD(day,5,@d);
        EXEC sp_executesql @sql,
            N'@t int, @g int, @u int, @u2 int, @recU int, @d0 date, @d1 date, @d3 date, @d5 date',
            @t, @g, @u, @u2, @recU, @d0, @d1, @d3, @d5;
    END TRY
    BEGIN CATCH
        SET @got = ERROR_NUMBER();
        SET @gotMsg = ERROR_MESSAGE();
    END CATCH
    WHILE @@TRANCOUNT > 0 ROLLBACK TRANSACTION;   -- vaka ne yaptıysa geri al

    IF ISNULL(@got, 0) <> ISNULL(@expected, 0)
        SET @failures += CONCAT(@name, N' (beklenen ', ISNULL(@expected, 0), N', gelen ', ISNULL(@got, 0),
                                N' ', ISNULL(@gotMsg, N''), N'); ');

    FETCH NEXT FROM c INTO @name, @sql, @expected;
END
CLOSE c;
DEALLOCATE c;

IF @failures <> N''
BEGIN
    DECLARE @m nvarchar(2048) = LEFT(N'Ödeme/iptal testi başarısız: ' + @failures, 2048);
    THROW 50000, @m, 1;
END

PRINT CONCAT(N'07_payment_cancel_expire: ', @count, N' vaka tamam (ödeme, idempotentlik, %50 iade, orantılı iade, süre dolumu, no-show)');
GO
