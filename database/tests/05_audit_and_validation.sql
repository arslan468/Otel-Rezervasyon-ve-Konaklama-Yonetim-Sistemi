/*
================================================================================
  05_audit_and_validation.sql — V004 TRIGGER'LARININ TESTİ
================================================================================
  NE TEST EDİLİR?
    A) Reddedilmesi gerekenler ve beklenen hata numarası:
       - Aynı otelde farklı tipte aynı oda numarası                         -> 51010
       - Rezervasyonu olan odanın tipini değiştirmek                       -> 51010
       - Aynı oda tipinde kesişen aktif sezon (INSERT ve UPDATE)           -> 51006
       - Ödemeyi başka rezervasyonun konaklamasına bağlamak                -> 51010
       - Ödeme tutarını sonradan değiştirmek                               -> 51010
       - Tahsilattan büyük iade, iki iadeyle sınırı aşmak, iadenin iadesi  -> 51004
    B) Kabul edilmesi gerekenler ve sonuçları:
       - Komşu sezon ([1 Eyl, 1 Eki) ile [1 Haz, 1 Eyl)) ve pasif kesişen sezon
       - Ön ödemenin check-in'de konaklamaya bağlanması (stay_id NULL -> dolu)
       - Rezervasyon INSERT -> audit_logs'ta INSERT satırı, yeni durum PENDING
       - Durum değişikliği -> UPDATE satırı, eski/yeni JSON, SESSION_CONTEXT'ten actor ve source
       - Tek INSERT ile 2 rezervasyon -> 2 log satırı (set-based)
       - Ödeme INSERT -> payments için log satırı, tutar JSON'da
       - Geri alınan (ROLLBACK) işlemin logu da geri alınır
  NASIL ÇALIŞIR? 04 ile aynı: her vaka kendi transaction'ında, ERROR_NUMBER() beklenenle
  karşılaştırılır, başarı vakaları sonucu kendisi doğrular, en sonda ROLLBACK.
  BAĞLANTI: database/migrations/V004__audit_and_validation.sql, scripts/migrate.py test, CI.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT OFF;

-- Parametreler: @h (otel), @t1 / @t2 (STANDARD / DELUXE tipleri), @r1 (101, T1),
-- @res1 (r1 rezervasyonu), @res2 (r2 rezervasyonu), @stay2 (res2'nin konaklaması),
-- @stay1 (res1'in konaklaması), @op1 (res1 oda ödemesi işlemi), @pay1 (2000 TL tahsilat),
-- @pm (ödeme yöntemi), @u (kullanıcı), @g (misafir).
DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max), expected int NULL);
INSERT INTO @cases VALUES
 -- A) Oda kuralları
 (N'aynı otelde farklı tipte aynı oda no',
  N'INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t2,''101'',1,''2026-01-01'')', 51010),
 (N'rezervasyonlu odanın tipini değiştirme',
  N'UPDATE dbo.rooms SET room_type_id=@t2 WHERE id=@r1', 51010),
 -- A) Sezon kuralları (taban veri: T1 için Yaz [2026-06-01, 2026-09-01))
 (N'kesişen aktif sezon (INSERT)',
  N'INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price) VALUES (@t1,N''Ağustos'',''2026-08-15'',''2026-09-10'',2000)', 51006),
 (N'güncelleme ile kesişen sezon (UPDATE)',
  N'INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price) VALUES (@t1,N''Ekim'',''2026-10-01'',''2026-11-01'',1200);
    UPDATE dbo.season_prices SET start_date=''2026-08-01'' WHERE name=N''Ekim'' AND room_type_id=@t1', 51006),
 (N'tek INSERT ile iki kesişen sezon',
  N'INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price) VALUES
      (@t2,N''A'',''2027-03-01'',''2027-04-01'',2000),(@t2,N''B'',''2027-03-15'',''2027-04-15'',2000)', 51006),
 -- A) Ödeme kuralları
 (N'ödeme başka rezervasyonun konaklamasında',
  N'INSERT dbo.payments(operation_id,stay_id,payment_method_id,entry_type,amount) VALUES (@op1,@stay2,@pm,''CHARGE'',100)', 51010),
 (N'ödeme tutarını değiştirme',
  N'UPDATE dbo.payments SET amount=1 WHERE id=@pay1', 51010),
 (N'tahsilattan büyük iade',
  N'INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id) VALUES (@op1,@pm,''REFUND'',2500,@pay1)', 51004),
 (N'iki iadeyle sınırı aşma',
  N'INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id) VALUES (@op1,@pm,''REFUND'',1500,@pay1);
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id) VALUES (@op1,@pm,''REFUND'',600,@pay1)', 51004),
 (N'iadenin iadesi',
  N'INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id) VALUES (@op1,@pm,''REFUND'',100,@pay1);
    DECLARE @rf int = SCOPE_IDENTITY();
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id) VALUES (@op1,@pm,''REFUND'',50,@rf)', 51004),

 -- B) Kabul edilmesi gerekenler
 (N'komşu sezon kabul',
  N'INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price) VALUES (@t1,N''Eylül'',''2026-09-01'',''2026-10-01'',1300)', NULL),
 (N'pasif kesişen sezon kabul',
  N'INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price,is_active) VALUES (@t1,N''Eski Yaz'',''2026-07-01'',''2026-08-01'',1800,0)', NULL),
 (N'sınırda iade (tam tutar) kabul',
  N'INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id) VALUES (@op1,@pm,''REFUND'',2000,@pay1)', NULL),
 (N'ön ödeme check-in''de konaklamaya bağlanır',
  N'UPDATE dbo.payments SET stay_id=@stay1 WHERE id=@pay1;
    IF (SELECT stay_id FROM dbo.payments WHERE id=@pay1) <> @stay1 THROW 50000, N''stay_id bağlanmadı'', 1;', NULL),
 (N'rezervasyon INSERT logu',
  N'IF NOT EXISTS (SELECT 1 FROM dbo.audit_logs WHERE table_name=''reservations'' AND record_id=@res1 AND action=''INSERT''
                   AND old_values IS NULL AND JSON_VALUE(new_values,''$.status'')=''PENDING'' AND source=''DATABASE'')
        THROW 50000, N''INSERT logu yok'', 1;', NULL),
 (N'durum değişikliği logu ve actor',
  N'EXEC sp_set_session_context N''actor_user_id'', @u;
    EXEC sp_set_session_context N''source'', ''API'';
    UPDATE dbo.reservations SET status=''CONFIRMED'', confirmed_at=SYSUTCDATETIME() WHERE id=@res1;
    EXEC sp_set_session_context N''actor_user_id'', NULL;
    EXEC sp_set_session_context N''source'', NULL;
    IF NOT EXISTS (SELECT 1 FROM dbo.audit_logs WHERE table_name=''reservations'' AND record_id=@res1 AND action=''UPDATE''
                   AND JSON_VALUE(old_values,''$.status'')=''PENDING'' AND JSON_VALUE(new_values,''$.status'')=''CONFIRMED''
                   AND actor_user_id=@u AND source=''API'')
        THROW 50000, N''UPDATE logu/actor yanlış'', 1;', NULL),
 (N'tek INSERT ile 2 rezervasyon = 2 log',
  N'DECLARE @before int = (SELECT COUNT(*) FROM dbo.audit_logs WHERE table_name=''reservations'' AND action=''INSERT'');
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id)
    VALUES (''M-1'',@g,@r1,''2026-12-20'',''2026-12-21'',1,SYSUTCDATETIME(),@u),(''M-2'',@g,@r1,''2026-12-22'',''2026-12-23'',1,SYSUTCDATETIME(),@u);
    IF (SELECT COUNT(*) FROM dbo.audit_logs WHERE table_name=''reservations'' AND action=''INSERT'') - @before <> 2
        THROW 50000, N''çok satırlı INSERT eksik loglandı'', 1;', NULL),
 (N'ödeme logu',
  N'IF NOT EXISTS (SELECT 1 FROM dbo.audit_logs WHERE table_name=''payments'' AND record_id=@pay1 AND action=''INSERT''
                   AND CAST(JSON_VALUE(new_values,''$.amount'') AS decimal(12,2))=2000)
        THROW 50000, N''ödeme logu yok'', 1;', NULL),
 (N'geri alınan işlemin logu da geri alınır',
  N'DECLARE @before int = (SELECT COUNT(*) FROM dbo.audit_logs);
    SAVE TRANSACTION ic;   -- iç kayıt noktası: sadece buraya kadar geri dönülecek
    UPDATE dbo.reservations SET party_size=1 WHERE id=@res1;
    ROLLBACK TRANSACTION ic;
    IF (SELECT COUNT(*) FROM dbo.audit_logs) <> @before
        THROW 50000, N''geri alınan değişikliğin logu kaldı'', 1;', NULL);

DECLARE @name nvarchar(100), @sql nvarchar(max), @expected int, @got int,
        @failures nvarchar(max) = N'', @count int = 0;
DECLARE @h int, @t1 int, @t2 int, @r1 int, @r2 int, @g int, @u int, @rec int, @pm int,
        @res1 int, @res2 int, @stay1 int, @stay2 int, @op1 int, @pay1 int;

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql, expected FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql, @expected;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @count += 1;
    BEGIN TRANSACTION;

    -- Taban veri: otel, 2 oda tipi, 2 oda, sezon, misafir, kullanıcı, resepsiyonist,
    -- ödeme yöntemi, 2 rezervasyon, 2 konaklama, 1 oda ödemesi.
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'STANDARD',N'Standart',2,N'x',1000);
    SET @t1 = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'DELUXE',N'Deluxe',3,N'x',1500);
    SET @t2 = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t1,'101',1,'2026-01-01');
    SET @r1 = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t2,'201',2,'2026-01-01');
    SET @r2 = SCOPE_IDENTITY();
    INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price) VALUES (@t1,N'Yaz','2026-06-01','2026-09-01',1400);
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date)
        VALUES (N'Ece',N'Test','PASSPORT','DE',N'P555','1992-03-03');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'ece@test.local','h','GUEST',@g);
    SET @u = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'R',N'S','RECEPTION','2026-01-01');
    SET @rec = SCOPE_IDENTITY();
    INSERT dbo.payment_methods(code,name) VALUES ('TST_CASH',N'Nakit');
    SET @pm = SCOPE_IDENTITY();
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id)
        VALUES ('E-1',@g,@r1,'2026-12-10','2026-12-12',2,DATEADD(minute,30,SYSUTCDATETIME()),@u);
    SET @res1 = SCOPE_IDENTITY();
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id)
        VALUES ('E-2',@g,@r2,'2026-12-10','2026-12-12',2,DATEADD(minute,30,SYSUTCDATETIME()),@u);
    SET @res2 = SCOPE_IDENTITY();
    INSERT dbo.stays(reservation_id,actual_check_in_at,check_in_staff_id) VALUES (@res1,SYSUTCDATETIME(),@rec);
    SET @stay1 = SCOPE_IDENTITY();
    INSERT dbo.stays(reservation_id,actual_check_in_at,check_in_staff_id) VALUES (@res2,SYSUTCDATETIME(),@rec);
    SET @stay2 = SCOPE_IDENTITY();
    INSERT dbo.payment_operations(reservation_id,operation_type) VALUES (@res1,'ROOM_PAYMENT');
    SET @op1 = SCOPE_IDENTITY();
    -- Ön ödeme: henüz konaklama yokmuş gibi stay_id NULL (check-in'de bağlanacak).
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount) VALUES (@op1,@pm,'CHARGE',2000);
    SET @pay1 = SCOPE_IDENTITY();

    SET @got = NULL;
    BEGIN TRY
        EXEC sp_executesql @sql,
            N'@h int, @t1 int, @t2 int, @r1 int, @g int, @u int, @pm int, @res1 int, @stay1 int, @stay2 int, @op1 int, @pay1 int',
            @h, @t1, @t2, @r1, @g, @u, @pm, @res1, @stay1, @stay2, @op1, @pay1;
    END TRY
    BEGIN CATCH
        SET @got = ERROR_NUMBER();
    END CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    -- Bir vaka session context'i kirletip hata verdiyse sonraki vakayı etkilemesin:
    EXEC sp_set_session_context N'actor_user_id', NULL;
    EXEC sp_set_session_context N'source', NULL;

    IF ISNULL(@got, 0) <> ISNULL(@expected, 0)
        SET @failures += CONCAT(@name, N' (beklenen ', ISNULL(@expected, 0), N', gelen ', ISNULL(@got, 0), N'); ');

    FETCH NEXT FROM c INTO @name, @sql, @expected;
END
CLOSE c;
DEALLOCATE c;

IF @failures <> N''
BEGIN
    DECLARE @m nvarchar(2048) = N'Audit/doğrulama testi başarısız: ' + @failures;
    THROW 50000, @m, 1;
END

PRINT CONCAT(N'05_audit_and_validation: ', @count, N' vaka tamam (audit logları, oda, sezon ve ödeme kuralları)');
GO
