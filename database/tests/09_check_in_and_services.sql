/*
================================================================================
  09_check_in_and_services.sql — CHECK-IN, ODA DURUMU TRIGGER'I VE EK HİZMET TESTİ
================================================================================
  NE TEST EDİLİR? (V007)
    Check-in : başarılı check-in -> stays satırı, oda OCCUPIED, rezervasyon CHECKED_IN, ön ödeme
               konaklamaya bağlı; misafir / başka otelin personeli 51007; ödenmemiş, erken,
               ikinci kez, temizlikteki oda 51003; eksik ödeme 51004.
    Trigger  : dolu odaya doğrudan stays INSERT 51003; check-out -> oda CLEANING + tek PENDING
               temizlik işi; yapılmış check-out'u geri almak 51010.
    Hizmet   : fiyat katalogdan; başka otelin hizmeti / geçersiz adet 51010; check-out sonrası 51003;
               misafir ekleyemez 51007; VOID gerekçeyle, ikinci VOID 51003, gerekçesiz 51010.
  NASIL? 06/07 ile aynı kalıp: vaka başına transaction, beklenen hata numarası, en sonda ROLLBACK.
  BAĞLANTI: V007__check_in_and_services.sql, scripts/migrate.py test, CI.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT OFF;

-- @pre: bugün..d+2 (2 gece x 1000) rezervasyon + 2000 TL ödeme => CONFIRMED rezervasyon @id.
DECLARE @pre nvarchar(600) = N'DECLARE @id int, @code varchar(20), @amt decimal(12,2), @stay int, @ss int;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d0, @d2, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"2000.00"}]''; ';
DECLARE @in nvarchar(200) = N'EXEC dbo.usp_check_in @recU, @id, @stay OUTPUT; ';
DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max), expected int NULL);
INSERT INTO @cases VALUES
 -- Check-in
 (N'başarılı check-in',
  @pre + @in + N'
    IF (SELECT status FROM dbo.reservations WHERE id=@id) <> ''CHECKED_IN'' THROW 50000, N''CHECKED_IN olmalı'', 1;
    IF (SELECT rm.status FROM dbo.rooms rm JOIN dbo.reservations r ON r.room_id=rm.id WHERE r.id=@id) <> ''OCCUPIED'' THROW 50000, N''oda OCCUPIED olmalı'', 1;
    IF EXISTS (SELECT 1 FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id WHERE o.reservation_id=@id AND ISNULL(p.stay_id,0)<>@stay)
        THROW 50000, N''ön ödeme konaklamaya bağlanmalı'', 1;', NULL),
 (N'misafir check-in yapamaz',          @pre + N'EXEC dbo.usp_check_in @u, @id, @stay OUTPUT;', 51007),
 (N'başka otelin resepsiyonu',          @pre + N'EXEC dbo.usp_check_in @recOtherU, @id, @stay OUTPUT;', 51007),
 (N'ödenmemiş rezervasyon',
  N'DECLARE @id int, @code varchar(20), @amt decimal(12,2), @stay int;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d0, @d2, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT; ' + @in, 51003),
 (N'giriş günü gelmeden',
  N'DECLARE @id int, @code varchar(20), @amt decimal(12,2), @stay int;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d3, @d5, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"2000.00"}]''; ' + @in, 51003),
 (N'oda temizlikte',
  @pre + N'UPDATE rm SET status=''CLEANING'' FROM dbo.rooms rm JOIN dbo.reservations r ON r.room_id=rm.id WHERE r.id=@id; ' + @in, 51003),
 (N'eksik ödeme (kısmi iade sonrası)',
  @pre + N'DECLARE @op int, @ch int;
    SELECT @ch = p.id FROM dbo.payments p JOIN dbo.payment_operations o ON o.id=p.operation_id WHERE o.reservation_id=@id;
    INSERT dbo.payment_operations(reservation_id,operation_type) VALUES (@id,''CANCELLATION'');
    SET @op = SCOPE_IDENTITY();
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id)
        SELECT @op, payment_method_id, ''REFUND'', 100, id FROM dbo.payments WHERE id=@ch; ' + @in, 51004),
 (N'ikinci check-in',                    @pre + @in + @in, 51003),

 -- Trigger (doğrudan SQL ile)
 (N'dolu odaya doğrudan konaklama',
  @pre + @in + N'
    DECLARE @id2 int;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d3, @d5, 1, @id2 OUTPUT, @code OUTPUT, @amt OUTPUT;
    -- @id2 aynı odaya (101) düşmezse testi anlamlı kılmak için odayı eşitle (tarihler çakışmıyor)
    UPDATE dbo.reservations SET room_id=(SELECT room_id FROM dbo.reservations WHERE id=@id) WHERE id=@id2;
    INSERT dbo.stays(reservation_id,actual_check_in_at,check_in_staff_id) VALUES (@id2,SYSUTCDATETIME(),@recS);', 51003),
 (N'check-out: oda CLEANING ve tek temizlik işi',
  @pre + @in + N'
    UPDATE dbo.stays SET actual_check_out_at=SYSUTCDATETIME(), check_out_staff_id=@recS WHERE id=@stay;
    DECLARE @room int = (SELECT room_id FROM dbo.reservations WHERE id=@id);
    IF (SELECT status FROM dbo.rooms WHERE id=@room) <> ''CLEANING'' THROW 50000, N''oda CLEANING olmalı'', 1;
    IF (SELECT COUNT(*) FROM dbo.cleaning_tasks WHERE room_id=@room AND status=''PENDING'' AND completed_at IS NULL) <> 1
        THROW 50000, N''tek açık temizlik işi olmalı'', 1;', NULL),
 (N'check-out geri alınamaz',
  @pre + @in + N'
    UPDATE dbo.stays SET actual_check_out_at=SYSUTCDATETIME(), check_out_staff_id=@recS WHERE id=@stay;
    UPDATE dbo.stays SET actual_check_out_at=NULL, check_out_staff_id=NULL WHERE id=@stay;', 51010),

 -- Ek hizmet
 (N'hizmet fiyatı katalogdan',
  @pre + @in + N'EXEC dbo.usp_add_stay_service @recU, @stay, @esBreakfast, 2, @ss OUTPUT;
    IF (SELECT unit_price FROM dbo.stay_services WHERE id=@ss) <> 300 OR (SELECT quantity FROM dbo.stay_services WHERE id=@ss) <> 2
        THROW 50000, N''300 x 2 olmalı'', 1;', NULL),
 (N'başka otelin hizmeti',               @pre + @in + N'EXEC dbo.usp_add_stay_service @recU, @stay, @esOther, 1, @ss OUTPUT;', 51010),
 (N'adet 0',                             @pre + @in + N'EXEC dbo.usp_add_stay_service @recU, @stay, @esBreakfast, 0, @ss OUTPUT;', 51010),
 (N'misafir hizmet ekleyemez',           @pre + @in + N'EXEC dbo.usp_add_stay_service @u, @stay, @esBreakfast, 1, @ss OUTPUT;', 51007),
 (N'check-out sonrası hizmet',
  @pre + @in + N'UPDATE dbo.stays SET actual_check_out_at=SYSUTCDATETIME(), check_out_staff_id=@recS WHERE id=@stay;
    EXEC dbo.usp_add_stay_service @recU, @stay, @esBreakfast, 1, @ss OUTPUT;', 51003),
 (N'hizmet VOID',
  @pre + @in + N'EXEC dbo.usp_add_stay_service @recU, @stay, @esBreakfast, 1, @ss OUTPUT;
    EXEC dbo.usp_void_stay_service @recU, @ss, N''Yanlış oda'';
    IF NOT EXISTS (SELECT 1 FROM dbo.stay_services WHERE id=@ss AND status=''VOID'' AND void_reason=N''Yanlış oda'' AND voided_by_staff_id=@recS)
        THROW 50000, N''VOID kaydı eksik'', 1;', NULL),
 (N'ikinci VOID',
  @pre + @in + N'EXEC dbo.usp_add_stay_service @recU, @stay, @esBreakfast, 1, @ss OUTPUT;
    EXEC dbo.usp_void_stay_service @recU, @ss, N''x'';
    EXEC dbo.usp_void_stay_service @recU, @ss, N''x'';', 51003),
 (N'gerekçesiz VOID',
  @pre + @in + N'EXEC dbo.usp_add_stay_service @recU, @stay, @esBreakfast, 1, @ss OUTPUT;
    EXEC dbo.usp_void_stay_service @recU, @ss, N'''';', 51010);

DECLARE @name nvarchar(100), @sql nvarchar(max), @expected int, @got int, @gotMsg nvarchar(400),
        @failures nvarchar(max) = N'', @count int = 0;
DECLARE @d date = CAST(dbo.fn_istanbul_now() AS date);
DECLARE @h int, @h2 int, @t int, @g int, @u int, @recS int, @recU int, @s2 int, @recOtherU int,
        @esBreakfast int, @esOther int;

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql, expected FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql, @expected;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @count += 1;
    BEGIN TRANSACTION;

    -- Taban veri: 2 otel; test oteli 2 odalı (temel 1000); misafir; iki otelin resepsiyonu;
    -- ödeme yöntemi; test otelinde kahvaltı (300), diğer otelde kahvaltı.
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TS2',N'Test 2',N'Test',N'Adres',N'000',N't@test.local',N'Diğer otel');
    SET @h2 = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'STANDARD',N'Standart',2,N'x',1000);
    SET @t = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t,'101',1,'2026-01-01'),(@t,'102',1,'2026-01-01');
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
        VALUES (N'Nil',N'Test','PASSPORT','DE',N'P901','1990-01-01',N'nil@test.local');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'nil@test.local','h','GUEST',@g);
    SET @u = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'R',N'S','RECEPTION','2026-01-01');
    SET @recS = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'rec9@test.local','h','RECEPTION',@recS);
    SET @recU = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h2,N'R',N'D','RECEPTION','2026-01-01');
    SET @s2 = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'rec9b@test.local','h','RECEPTION',@s2);
    SET @recOtherU = SCOPE_IDENTITY();
    INSERT dbo.payment_methods(code,name) VALUES ('TST_CARD',N'Test kart');
    INSERT dbo.extra_services(hotel_id,code,name,unit_price) VALUES (@h,'BREAKFAST',N'Kahvaltı',300);
    SET @esBreakfast = SCOPE_IDENTITY();
    INSERT dbo.extra_services(hotel_id,code,name,unit_price) VALUES (@h2,'BREAKFAST',N'Kahvaltı',250);
    SET @esOther = SCOPE_IDENTITY();

    SET @got = NULL; SET @gotMsg = NULL;
    BEGIN TRY
        DECLARE @d0 date = @d, @d2 date = DATEADD(day,2,@d), @d3 date = DATEADD(day,3,@d), @d5 date = DATEADD(day,5,@d);
        EXEC sp_executesql @sql,
            N'@t int, @g int, @u int, @recS int, @recU int, @recOtherU int, @esBreakfast int, @esOther int,
              @d0 date, @d2 date, @d3 date, @d5 date',
            @t, @g, @u, @recS, @recU, @recOtherU, @esBreakfast, @esOther, @d0, @d2, @d3, @d5;
    END TRY
    BEGIN CATCH
        SET @got = ERROR_NUMBER();
        SET @gotMsg = ERROR_MESSAGE();
    END CATCH
    WHILE @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

    IF ISNULL(@got, 0) <> ISNULL(@expected, 0)
        SET @failures += CONCAT(@name, N' (beklenen ', ISNULL(@expected, 0), N', gelen ', ISNULL(@got, 0),
                                N' ', ISNULL(@gotMsg, N''), N'); ');

    FETCH NEXT FROM c INTO @name, @sql, @expected;
END
CLOSE c;
DEALLOCATE c;

IF @failures <> N''
BEGIN
    DECLARE @m nvarchar(2048) = LEFT(N'Check-in/hizmet testi başarısız: ' + @failures, 2048);
    THROW 50000, @m, 1;
END

PRINT CONCAT(N'09_check_in_and_services: ', @count, N' vaka tamam (check-in, oda durumu trigger''ı, ek hizmet ve VOID)');
GO
