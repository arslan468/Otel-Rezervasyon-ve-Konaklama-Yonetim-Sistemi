/*
================================================================================
  10_check_out_and_rollback.sql — HESAP, CHECK-OUT, TEMİZLİK VE ROLLBACK KANITI
================================================================================
  NE TEST EDİLİR? (V008)
    A BÖLÜMÜ — iş kuralları (06/07/09 ile aynı kalıp: vaka başına transaction, sonunda ROLLBACK):
      Hesap    : 2 gece x 1000 + 2 kahvaltı x 300 = 2600, ödenen 2000, bakiye 600; VOID hizmet
                 hesaba girmez; misafir kendi hesabını görebilir.
      Check-out: başarılı çıkış (COMPLETED, oda CLEANING, tek temizlik işi, CHECKOUT ödemesi
                 konaklamaya bağlı); bakiye 0 iken parça gerekmez; eksik tutar / bakiye 0 iken
                 ödeme 51004; bölünmüş ödeme (kart + nakit); geçersiz yöntem 51010; ikinci
                 check-out 51003; misafir 51007.
      Geç çıkış: son gece x 2 = +2000; aynı gün odaya yeni misafir girecekse 51001.
      Erken çıkış: kalan gecelerin kilitleri silinir, oda o tarihlere yeniden satılabilir.
      Temizlik : kat görevlisi DONE -> oda AVAILABLE; resepsiyona atanırsa 51010;
                 DONE işi geri açmak 51003.
    B BÖLÜMÜ — ROLLBACK KANITI (hocanın "TRANSACTION" sorusuna canlı cevap):
      Gerçek (COMMIT edilmiş) bir konaklama kurulur; cleaning_tasks'a INSERT'te HER ZAMAN hata
      veren geçici bir trigger (tr_test_fail_cleaning, hata 50999) eklenir ve geç çıkışlı
      check-out çağrılır. Check-out'un son adımlarından biri (temizlik işi açmak) patlar.
      Beklenen: 50999 hatası VE önce/sonra fotoğrafı (ödeme sayısı ve toplamı, geç çıkış satırı,
      konaklama açık mı, rezervasyon durumu, oda durumu, temizlik işi, kilitler) BİREBİR aynı.
      Yani o ana kadar yazılmış geç çıkış satırı ve ödeme satırları da geri alınmıştır.
  NEDEN B BÖLÜMÜ A GİBİ DIŞ TRANSACTION İÇİNDE DEĞİL?
    Procedure hata yakalayınca ROLLBACK TRANSACTION yapar; bu, iç içe transaction'larda EN DIŞTAKİ
    dahil hepsini geri alır. Dış transaction içinde kursaydık kurulum verisi de silinir, "önce"
    ile karşılaştıracak bir şey kalmazdı. Bu yüzden veri gerçekten COMMIT edilir, test bitince
    (ve başlamadan önce, yarım kalmış eski bir çalıştırmaya karşı) 'TRB' otelinin tüm verisi
    temizleme betiğiyle silinir; geçici trigger da kaldırılır.
  BAĞLANTI: V008__check_out.sql (fn_stay_bill, usp_calculate_stay_total, usp_check_out,
            tr_cleaning_tasks_room_status), V007 tr_stays_room_status, scripts/migrate.py test, CI.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT OFF;

-- ============================================================================
-- A BÖLÜMÜ — iş kuralları
-- ============================================================================
-- @pre : bugün..d+2 (2 gece x 1000) rezervasyon + 2000 ödeme + check-in => açık konaklama @stay.
-- @svc : 2 kahvaltı (300) => hesap 2600, bakiye 600.
-- @out : bakiyeyi kartla ödeyerek normal check-out.
-- @done: açık temizlik işini kat görevlisi bitirir.
DECLARE @pre nvarchar(800) = N'DECLARE @id int, @code varchar(20), @amt decimal(12,2), @stay int, @ss int, @id2 int;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d0, @d2, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"2000.00"}]'';
    EXEC dbo.usp_check_in @recU, @id, @stay OUTPUT;
    DECLARE @room int = (SELECT room_id FROM dbo.reservations WHERE id = @id); ';
DECLARE @svc nvarchar(200) = N'EXEC dbo.usp_add_stay_service @recU, @stay, @es, 2, @ss OUTPUT; ';
DECLARE @out nvarchar(200) = N'EXEC dbo.usp_check_out @recU, @stay, 0, N''[{"methodCode":"TST_CARD","amount":"600.00"}]''; ';
DECLARE @done nvarchar(300) = N'UPDATE dbo.cleaning_tasks SET status = ''DONE'', assigned_staff_id = @hkS,
        started_at = SYSUTCDATETIME(), completed_at = SYSUTCDATETIME()
    WHERE room_id = @room AND status = ''PENDING''; ';

DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max), expected int NULL);
INSERT INTO @cases VALUES
 -- Hesap
 (N'hesap 2600, bakiye 600',
  @pre + @svc + N'
    IF NOT EXISTS (SELECT 1 FROM dbo.fn_stay_bill(@stay)
                   WHERE room_amount = 2000 AND services_amount = 600 AND adjustments_amount = 0
                     AND total_amount = 2600 AND net_paid_amount = 2000 AND balance_amount = 600)
        THROW 50000, N''hesap 2600 / bakiye 600 olmalı'', 1;', NULL),
 (N'VOID hizmet hesaba girmez',
  @pre + @svc + N'DECLARE @ss2 int;
    EXEC dbo.usp_add_stay_service @recU, @stay, @es, 1, @ss2 OUTPUT;
    EXEC dbo.usp_void_stay_service @recU, @ss2, N''Yanlış giriş'';
    IF (SELECT total_amount FROM dbo.fn_stay_bill(@stay)) <> 2600 THROW 50000, N''VOID hariç 2600 olmalı'', 1;', NULL),
 (N'misafir kendi hesabını görür',      @pre + N'EXEC dbo.usp_calculate_stay_total @u, @stay;', NULL),

 -- Check-out
 (N'başarılı check-out',
  @pre + @svc + @out + N'
    IF (SELECT status FROM dbo.reservations WHERE id = @id) <> ''COMPLETED'' THROW 50000, N''COMPLETED olmalı'', 1;
    IF (SELECT status FROM dbo.rooms WHERE id = @room) <> ''CLEANING'' THROW 50000, N''oda CLEANING olmalı'', 1;
    IF (SELECT COUNT(*) FROM dbo.cleaning_tasks WHERE room_id = @room AND status = ''PENDING'') <> 1
        THROW 50000, N''tek PENDING temizlik işi olmalı'', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.payments p JOIN dbo.payment_operations o ON o.id = p.operation_id
                   WHERE o.reservation_id = @id AND o.operation_type = ''CHECKOUT''
                     AND p.amount = 600 AND p.stay_id = @stay AND p.received_by_staff_id = @recS)
        THROW 50000, N''600 TL CHECKOUT ödemesi konaklamaya bağlı olmalı'', 1;
    IF (SELECT balance_amount FROM dbo.fn_stay_bill(@stay)) <> 0 THROW 50000, N''bakiye 0 olmalı'', 1;', NULL),
 (N'bakiye 0: ödeme parçası gerekmez',
  @pre + N'EXEC dbo.usp_check_out @recU, @stay;
    IF EXISTS (SELECT 1 FROM dbo.payment_operations WHERE reservation_id = @id AND operation_type = ''CHECKOUT'')
        THROW 50000, N''sıfır tutarlı CHECKOUT işlemi yazılmamalı'', 1;', NULL),
 (N'eksik tutar',
  @pre + @svc + N'EXEC dbo.usp_check_out @recU, @stay, 0, N''[{"methodCode":"TST_CARD","amount":"500.00"}]'';', 51004),
 (N'bakiye 0 iken ödeme',
  @pre + N'EXEC dbo.usp_check_out @recU, @stay, 0, N''[{"methodCode":"TST_CARD","amount":"100.00"}]'';', 51004),
 (N'bölünmüş ödeme 400 + 200',
  @pre + @svc + N'EXEC dbo.usp_check_out @recU, @stay, 0,
        N''[{"methodCode":"TST_CARD","amount":"400.00"},{"methodCode":"TST_CASH","amount":"200.00"}]'';
    IF (SELECT COUNT(*) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id = p.operation_id
        WHERE o.reservation_id = @id AND o.operation_type = ''CHECKOUT'') <> 2
        THROW 50000, N''iki ödeme satırı olmalı'', 1;', NULL),
 (N'geçersiz ödeme yöntemi',
  @pre + @svc + N'EXEC dbo.usp_check_out @recU, @stay, 0, N''[{"methodCode":"YOK","amount":"600.00"}]'';', 51010),
 (N'ikinci check-out',                   @pre + @svc + @out + @out, 51003),
 (N'misafir check-out yapamaz',
  @pre + N'EXEC dbo.usp_check_out @u, @stay;', 51007),

 -- Geç çıkış
 (N'geç çıkış: son gece x 2',
  @pre + @svc + N'EXEC dbo.usp_check_out @recU, @stay, 1, N''[{"methodCode":"TST_CARD","amount":"2600.00"}]'';
    IF NOT EXISTS (SELECT 1 FROM dbo.stay_adjustments WHERE stay_id = @stay AND code = ''LATE_CHECKOUT'' AND amount = 2000)
        THROW 50000, N''2000 TL geç çıkış satırı olmalı'', 1;', NULL),
 (N'geç çıkış: aynı gün yeni misafir',
  @pre + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d2, @d4, 1, @id2 OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_pay_reservation @u, @id2, N''[{"methodCode":"TST_CARD","amount":"2000.00"}]'';
    EXEC dbo.usp_check_out @recU, @stay, 1, N''[{"methodCode":"TST_CARD","amount":"2000.00"}]'';', 51001),

 -- Erken çıkış: bugün çıkan misafirin kullanılmayan gecelerinin kilitleri silinir.
 (N'erken çıkış: kalan geceler serbest',
  N'DECLARE @id int, @code varchar(20), @amt decimal(12,2), @stay int, @id2 int;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d0, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_pay_reservation @u, @id, N''[{"methodCode":"TST_CARD","amount":"3000.00"}]'';
    EXEC dbo.usp_check_in @recU, @id, @stay OUTPUT;
    EXEC dbo.usp_check_out @recU, @stay;
    IF EXISTS (SELECT 1 FROM dbo.room_night_locks WHERE reservation_id = @id AND night_date >= @d0)
        THROW 50000, N''bugünden sonraki kilitler silinmeli'', 1;
    IF (SELECT COUNT(*) FROM dbo.reservation_nights WHERE reservation_id = @id) <> 3
        THROW 50000, N''gece fiyatları (geçmiş kayıt) silinmemeli'', 1;
    -- Tek odalı otel: yeni blokaj başarılıysa geceler gerçekten serbest kalmıştır.
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id2 OUTPUT, @code OUTPUT, @amt OUTPUT;', NULL),

 -- Temizlik
 (N'temizlik DONE: oda AVAILABLE',
  @pre + @svc + @out + @done + N'
    IF (SELECT status FROM dbo.rooms WHERE id = @room) <> ''AVAILABLE'' THROW 50000, N''oda AVAILABLE olmalı'', 1;', NULL),
 (N'temizlik resepsiyona atanamaz',
  @pre + N'EXEC dbo.usp_check_out @recU, @stay;
    UPDATE dbo.cleaning_tasks SET status = ''DONE'', assigned_staff_id = @recS, completed_at = SYSUTCDATETIME()
    WHERE room_id = @room AND status = ''PENDING'';', 51010),
 (N'tamamlanan temizlik geri açılamaz',
  @pre + N'EXEC dbo.usp_check_out @recU, @stay; ' + @done + N'
    UPDATE dbo.cleaning_tasks SET status = ''PENDING'', completed_at = NULL WHERE room_id = @room;', 51003);

DECLARE @name nvarchar(100), @sql nvarchar(max), @expected int, @got int, @gotMsg nvarchar(400),
        @failures nvarchar(max) = N'', @count int = 0;
DECLARE @d date = CAST(dbo.fn_istanbul_now() AS date);
DECLARE @h int, @t int, @g int, @u int, @recS int, @recU int, @hkS int, @es int;
DECLARE @d0 date = @d, @d1 date = DATEADD(day, 1, @d), @d2 date = DATEADD(day, 2, @d),
        @d3 date = DATEADD(day, 3, @d), @d4 date = DATEADD(day, 4, @d);

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql, expected FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql, @expected;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @count += 1;
    BEGIN TRANSACTION;

    -- Taban veri: TEK odalı test oteli (temel fiyat 1000) — böylece her blokaj aynı odaya düşer
    -- ve "aynı gün yeni misafir" / "geceler serbest kaldı mı" senaryoları kesinleşir.
    -- Misafir + kullanıcısı, resepsiyon + kullanıcısı, kat görevlisi (kullanıcı gerekmez:
    -- temizlik ekranı 11. günde), iki ödeme yöntemi, kahvaltı 300.
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'STANDARD',N'Standart',2,N'x',1000);
    SET @t = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t,'101',1,'2026-01-01');
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
        VALUES (N'Ada',N'Test','PASSPORT','DE',N'P910','1990-01-01',N'ada@test.local');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'ada@test.local','h','GUEST',@g);
    SET @u = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'R',N'S','RECEPTION','2026-01-01');
    SET @recS = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'rec10@test.local','h','RECEPTION',@recS);
    SET @recU = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'K',N'G','HOUSEKEEPING','2026-01-01');
    SET @hkS = SCOPE_IDENTITY();
    INSERT dbo.payment_methods(code,name) VALUES ('TST_CARD',N'Test kart'), ('TST_CASH',N'Test nakit');
    INSERT dbo.extra_services(hotel_id,code,name,unit_price) VALUES (@h,'BREAKFAST',N'Kahvaltı',300);
    SET @es = SCOPE_IDENTITY();

    SET @got = NULL; SET @gotMsg = NULL;
    BEGIN TRY
        EXEC sp_executesql @sql,
            N'@t int, @g int, @u int, @recS int, @recU int, @hkS int, @es int,
              @d0 date, @d1 date, @d2 date, @d3 date, @d4 date',
            @t, @g, @u, @recS, @recU, @hkS, @es, @d0, @d1, @d2, @d3, @d4;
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

-- ============================================================================
-- B BÖLÜMÜ — ROLLBACK KANITI (gerçek, COMMIT edilmiş veriyle)
-- ============================================================================
-- Temizleme betiği: 'TRB' otelinin bütün izlerini yabancı anahtar sırasına göre siler
-- (önce çocuk tablolar: iade -> ödeme -> işlem -> hizmet/ek ücret -> konaklama -> temizlik ->
-- kilit/gece/misafir bağı -> rezervasyon -> audit -> kullanıcı -> personel -> katalog).
-- Test başında da çalışır: önceki bir çalıştırma yarıda kesildiyse artığı temizler.
DECLARE @cleanup nvarchar(max) = N'
    IF OBJECT_ID(N''dbo.tr_test_fail_cleaning'', N''TR'') IS NOT NULL DROP TRIGGER dbo.tr_test_fail_cleaning;
    EXEC sp_set_session_context N''actor_user_id'', NULL;
    DECLARE @h int = (SELECT id FROM dbo.hotels WHERE code = ''TRB'');
    DECLARE @res TABLE (id int PRIMARY KEY);
    DECLARE @pay TABLE (id int PRIMARY KEY);
    DECLARE @usr TABLE (id int PRIMARY KEY);
    INSERT @res SELECT r.id FROM dbo.reservations r JOIN dbo.rooms rm ON rm.id = r.room_id
        JOIN dbo.room_types rt ON rt.id = rm.room_type_id WHERE rt.hotel_id = @h;
    INSERT @pay SELECT p.id FROM dbo.payments p JOIN dbo.payment_operations po ON po.id = p.operation_id
        WHERE po.reservation_id IN (SELECT id FROM @res);
    INSERT @usr SELECT id FROM dbo.users WHERE email LIKE N''%@trb.test'';
    DELETE FROM dbo.payments WHERE id IN (SELECT id FROM @pay) AND original_payment_id IS NOT NULL;
    DELETE FROM dbo.payments WHERE id IN (SELECT id FROM @pay);
    DELETE FROM dbo.payment_operations WHERE reservation_id IN (SELECT id FROM @res);
    DELETE ss FROM dbo.stay_services ss JOIN dbo.stays s ON s.id = ss.stay_id WHERE s.reservation_id IN (SELECT id FROM @res);
    DELETE sa FROM dbo.stay_adjustments sa JOIN dbo.stays s ON s.id = sa.stay_id WHERE s.reservation_id IN (SELECT id FROM @res);
    DELETE FROM dbo.stays WHERE reservation_id IN (SELECT id FROM @res);
    DELETE ct FROM dbo.cleaning_tasks ct JOIN dbo.rooms rm ON rm.id = ct.room_id
        JOIN dbo.room_types rt ON rt.id = rm.room_type_id WHERE rt.hotel_id = @h;
    DELETE FROM dbo.room_night_locks WHERE reservation_id IN (SELECT id FROM @res);
    DELETE FROM dbo.reservation_nights WHERE reservation_id IN (SELECT id FROM @res);
    DELETE FROM dbo.reservation_guests WHERE reservation_id IN (SELECT id FROM @res);
    DELETE FROM dbo.email_outbox WHERE reservation_id IN (SELECT id FROM @res);
    DELETE FROM dbo.reservations WHERE id IN (SELECT id FROM @res);
    DELETE FROM dbo.audit_logs
    WHERE (table_name = ''reservations'' AND record_id IN (SELECT id FROM @res))
       OR (table_name = ''payments'' AND record_id IN (SELECT id FROM @pay))
       OR actor_user_id IN (SELECT id FROM @usr);
    DELETE FROM dbo.users WHERE id IN (SELECT id FROM @usr);
    DELETE FROM dbo.staff WHERE hotel_id = @h;
    DELETE FROM dbo.extra_services WHERE hotel_id = @h;
    DELETE rm FROM dbo.rooms rm JOIN dbo.room_types rt ON rt.id = rm.room_type_id WHERE rt.hotel_id = @h;
    DELETE FROM dbo.room_types WHERE hotel_id = @h;
    DELETE FROM dbo.hotels WHERE id = @h;
    DELETE FROM dbo.guests WHERE email = N''misafir@trb.test'';
    DELETE FROM dbo.payment_methods WHERE code = ''TRB_CARD''; ';
EXEC (@cleanup);

-- Kurulum: her ifade kendi başına COMMIT edilir (dış transaction yok).
DECLARE @bH int, @bT int, @bG int, @bU int, @bRecS int, @bRecU int, @bEs int,
        @bId int, @bCode varchar(20), @bAmt decimal(12,2), @bStay int, @bSs int,
        @bGot int, @bMsg nvarchar(400), @before nvarchar(600), @after nvarchar(600),
        @rbError nvarchar(800) = N'';
INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
    VALUES ('TRB',N'Rollback Test',N'Test',N'Adres',N'000',N'r@trb.test',N'Rollback kanıt oteli');
SET @bH = SCOPE_IDENTITY();
INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@bH,'STANDARD',N'Standart',2,N'x',1000);
SET @bT = SCOPE_IDENTITY();
INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@bT,'101',1,'2026-01-01');
INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
    VALUES (N'Rol',N'Back','PASSPORT','DE',N'P911','1990-01-01',N'misafir@trb.test');
SET @bG = SCOPE_IDENTITY();
INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'misafir@trb.test','h','GUEST',@bG);
SET @bU = SCOPE_IDENTITY();
INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@bH,N'R',N'B','RECEPTION','2026-01-01');
SET @bRecS = SCOPE_IDENTITY();
INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'resepsiyon@trb.test','h','RECEPTION',@bRecS);
SET @bRecU = SCOPE_IDENTITY();
INSERT dbo.payment_methods(code,name) VALUES ('TRB_CARD',N'Rollback kart');
INSERT dbo.extra_services(hotel_id,code,name,unit_price) VALUES (@bH,'BREAKFAST',N'Kahvaltı',300);
SET @bEs = SCOPE_IDENTITY();

BEGIN TRY
    -- Gerçek akış: blokaj -> ödeme -> check-in -> 2 kahvaltı. Hepsi COMMIT edilir.
    DECLARE @bOut date = DATEADD(day, 2, @d);
    EXEC dbo.usp_create_reservation_hold @bU, @bG, @bT, @d, @bOut, 1, @bId OUTPUT, @bCode OUTPUT, @bAmt OUTPUT;
    EXEC dbo.usp_pay_reservation @bU, @bId, N'[{"methodCode":"TRB_CARD","amount":"2000.00"}]';
    EXEC dbo.usp_check_in @bRecU, @bId, @bStay OUTPUT;
    EXEC dbo.usp_add_stay_service @bRecU, @bStay, @bEs, 2, @bSs OUTPUT;

    -- Yapay arıza: temizlik işi açılmak istendiği an hata. CREATE TRIGGER kendi batch'inde
    -- olmak zorunda olduğu için dinamik SQL ile oluşturulur.
    EXEC (N'CREATE TRIGGER dbo.tr_test_fail_cleaning ON dbo.cleaning_tasks AFTER INSERT AS
            BEGIN THROW 50999, N''Yapay hata: temizlik işi açılamadı (rollback testi)'', 1; END');

    -- ÖNCE fotoğrafı
    SET @before = CONCAT(
        N'ödeme=',   (SELECT COUNT(*) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id = p.operation_id WHERE o.reservation_id = @bId),
        N' toplam=', (SELECT SUM(p.amount) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id = p.operation_id WHERE o.reservation_id = @bId),
        N' işlem=',  (SELECT COUNT(*) FROM dbo.payment_operations WHERE reservation_id = @bId),
        N' ekücret=',(SELECT COUNT(*) FROM dbo.stay_adjustments WHERE stay_id = @bStay),
        N' açık=',   (SELECT COUNT(*) FROM dbo.stays WHERE id = @bStay AND actual_check_out_at IS NULL),
        N' durum=',  (SELECT status FROM dbo.reservations WHERE id = @bId),
        N' oda=',    (SELECT rm.status FROM dbo.rooms rm JOIN dbo.room_types rt ON rt.id = rm.room_type_id WHERE rt.hotel_id = @bH),
        N' temizlik=',(SELECT COUNT(*) FROM dbo.cleaning_tasks ct JOIN dbo.rooms rm ON rm.id = ct.room_id JOIN dbo.room_types rt ON rt.id = rm.room_type_id WHERE rt.hotel_id = @bH),
        N' kilit=',  (SELECT COUNT(*) FROM dbo.room_night_locks WHERE reservation_id = @bId));

    -- Geç çıkışlı check-out: ek ücret satırı + 2600 TL ödeme yazılır, SONRA temizlik işi patlar.
    BEGIN TRY
        EXEC dbo.usp_check_out @bRecU, @bStay, 1, N'[{"methodCode":"TRB_CARD","amount":"2600.00"}]';
    END TRY
    BEGIN CATCH
        SET @bGot = ERROR_NUMBER();
        SET @bMsg = ERROR_MESSAGE();
    END CATCH
    WHILE @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

    -- SONRA fotoğrafı (aynı sorgu)
    SET @after = CONCAT(
        N'ödeme=',   (SELECT COUNT(*) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id = p.operation_id WHERE o.reservation_id = @bId),
        N' toplam=', (SELECT SUM(p.amount) FROM dbo.payments p JOIN dbo.payment_operations o ON o.id = p.operation_id WHERE o.reservation_id = @bId),
        N' işlem=',  (SELECT COUNT(*) FROM dbo.payment_operations WHERE reservation_id = @bId),
        N' ekücret=',(SELECT COUNT(*) FROM dbo.stay_adjustments WHERE stay_id = @bStay),
        N' açık=',   (SELECT COUNT(*) FROM dbo.stays WHERE id = @bStay AND actual_check_out_at IS NULL),
        N' durum=',  (SELECT status FROM dbo.reservations WHERE id = @bId),
        N' oda=',    (SELECT rm.status FROM dbo.rooms rm JOIN dbo.room_types rt ON rt.id = rm.room_type_id WHERE rt.hotel_id = @bH),
        N' temizlik=',(SELECT COUNT(*) FROM dbo.cleaning_tasks ct JOIN dbo.rooms rm ON rm.id = ct.room_id JOIN dbo.room_types rt ON rt.id = rm.room_type_id WHERE rt.hotel_id = @bH),
        N' kilit=',  (SELECT COUNT(*) FROM dbo.room_night_locks WHERE reservation_id = @bId));

    IF ISNULL(@bGot, 0) <> 50999
        SET @rbError += CONCAT(N'rollback: 50999 bekleniyordu, gelen ', ISNULL(@bGot, 0), N' ', ISNULL(@bMsg, N''), N'; ');
    IF @before <> @after
        SET @rbError += CONCAT(N'rollback: veri değişti! önce [', @before, N'] sonra [', @after, N']; ');
    -- Kanıtı CI günlüğüne yaz: sunumda "işte önce/sonra aynı" diye gösterilebilir.
    PRINT CONCAT(N'10 rollback kanıtı: önce [', @before, N'] sonra [', @after, N']');
END TRY
BEGIN CATCH
    SET @rbError += CONCAT(N'rollback kurulumu hata verdi: ', ERROR_NUMBER(), N' ', ERROR_MESSAGE(), N'; ');
    WHILE @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH

-- Temizlik her durumda: geçici trigger ve TRB verisi silinir.
EXEC (@cleanup);
IF OBJECT_ID(N'dbo.tr_test_fail_cleaning', N'TR') IS NOT NULL OR EXISTS (SELECT 1 FROM dbo.hotels WHERE code = 'TRB')
    SET @rbError += N'temizleme eksik kaldı; ';

SET @failures += @rbError;
IF @failures <> N''
BEGIN
    DECLARE @m nvarchar(2048) = LEFT(N'Check-out/rollback testi başarısız: ' + @failures, 2048);
    THROW 50000, @m, 1;
END

PRINT CONCAT(N'10_check_out_and_rollback: ', @count, N' vaka + rollback kanıtı tamam (hesap, check-out, geç/erken çıkış, temizlik)');
GO
