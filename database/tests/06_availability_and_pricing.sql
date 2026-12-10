/*
================================================================================
  06_availability_and_pricing.sql — BOŞ ODA ARAMA, FİYAT VE REZERVASYON OLUŞTURMA TESTİ
================================================================================
  NE TEST EDİLİR? (V005)
    - Gece fiyatı: sezon içindeki geceler sezon fiyatı, dışındakiler temel fiyat.
    - Fiyat snapshot'ı: sezon fiyatı sonradan değişse de rezervasyonun geceleri değişmez.
    - Oda seçimi: en küçük numaralı boş oda; dolunca sıradaki; hepsi doluysa 51001.
    - Süresi dolmuş PENDING engel değildir; yeni hold onu EXPIRED yapar.
    - Bakımdaki (MAINTENANCE) oda satılmaz.
    - usp_find_available_rooms doğru oda sayısını ve tutarı döndürür.
    - Hatalar: kapasite 51005, geçmiş tarih ve 30+ gece 51010, yetkisiz kullanıcı 51007.
    - Rezervasyon numarası biçimi: AHyyMMdd-00000.
  TARİHLER: Testler "bugün"e göre göreli tarih kullanır (@d = İstanbul tarihi); böylece
  test hangi gün çalışırsa çalışsın geçmiş tarih hatasına düşmez.
  NASIL ÇALIŞIR? 04/05 ile aynı kalıp: her vaka kendi transaction'ında, ERROR_NUMBER()
  beklenenle karşılaştırılır, en sonda ROLLBACK.
  BAĞLANTI: V005__availability_and_hold.sql, scripts/migrate.py test, CI.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT OFF;

-- Parametreler: @d (bugün), @t (oda tipi, kapasite 2, temel 1000), @r101 / @r102 (odalar),
-- @sp (sezon: [d+10, d+12) gecelik 1500), @g / @u (misafir ve hesabı), @g2 / @u2 (başka misafir),
-- @recU (aynı otelin resepsiyonu), @recOtherU (başka otelin resepsiyonu).
-- @hold: usp_create_reservation_hold çağrısının ortak başı (OUTPUT değişkenleri dahil).
DECLARE @hold nvarchar(400) = N'DECLARE @id int, @code varchar(20), @amt decimal(12,2); ';
DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max), expected int NULL);
INSERT INTO @cases VALUES
 (N'sezonlu gece fiyatı ve en küçük oda',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d9, @d13, 2, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    -- 4 gece: d+9 temel 1000, d+10 ve d+11 sezon 1500, d+12 temel 1000 => 5000
    IF @amt <> 5000 THROW 50000, N''toplam 5000 olmalı'', 1;
    IF (SELECT COUNT(*) FROM dbo.reservation_nights WHERE reservation_id=@id) <> 4 THROW 50000, N''4 gece olmalı'', 1;
    IF (SELECT COUNT(*) FROM dbo.reservation_nights WHERE reservation_id=@id AND season_price_id=@sp) <> 2 THROW 50000, N''2 sezon gecesi olmalı'', 1;
    IF (SELECT room_id FROM dbo.reservations WHERE id=@id) <> @r101 THROW 50000, N''en küçük oda (101) seçilmeli'', 1;
    IF (SELECT COUNT(*) FROM dbo.room_night_locks WHERE reservation_id=@id) <> 4 THROW 50000, N''trigger 4 kilit yazmalı'', 1;
    IF (SELECT status FROM dbo.reservations WHERE id=@id) <> ''PENDING'' THROW 50000, N''PENDING olmalı'', 1;', NULL),
 (N'rezervasyon numarası biçimi',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d2, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    IF @code NOT LIKE ''AH[0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9]'' THROW 50000, N''numara biçimi yanlış'', 1;', NULL),
 (N'fiyat snapshot''ı sonradan değişmez',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d9, @d13, 2, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    UPDATE dbo.season_prices SET nightly_price=9999 WHERE id=@sp;
    IF (SELECT SUM(unit_price) FROM dbo.reservation_nights WHERE reservation_id=@id) <> 5000 THROW 50000, N''snapshot değişti'', 1;', NULL),
 (N'ikinci rezervasyon sıradaki odaya',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    IF (SELECT room_id FROM dbo.reservations WHERE id=@id) <> @r102 THROW 50000, N''102 seçilmeli'', 1;', NULL),
 (N'oda tipi doluysa 51001',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d2, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;', 51001),
 (N'süresi dolmuş PENDING engel değil',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    DECLARE @old int = @id;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    -- 101 rezervasyonunun süresini geçmişe çek (30 dakika dolmuş gibi)
    UPDATE dbo.reservations SET hold_expires_at=DATEADD(minute,-1,SYSUTCDATETIME()) WHERE id=@old;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    IF (SELECT room_id FROM dbo.reservations WHERE id=@id) <> @r101 THROW 50000, N''boşalan 101 seçilmeli'', 1;
    IF (SELECT status FROM dbo.reservations WHERE id=@old) <> ''EXPIRED'' THROW 50000, N''eski hold EXPIRED olmalı'', 1;', NULL),
 (N'bakımdaki oda satılmaz',
  @hold + N'UPDATE dbo.rooms SET status=''MAINTENANCE'' WHERE id=@r101;
    EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    IF (SELECT room_id FROM dbo.reservations WHERE id=@id) <> @r102 THROW 50000, N''bakımdaki 101 atlanmalı'', 1;', NULL),
 (N'arama: dolu oda listelenmez, tutar doğru',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d9, @d13, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    DECLARE @r TABLE (room_id int, room_type_id int, room_type_code varchar(20), room_number varchar(10), nights int, total_room_amount decimal(12,2));
    INSERT INTO @r EXEC dbo.usp_find_available_rooms @h, @t, @d9, @d13, 1;   -- INSERT ... EXEC: sonucu tabloya al
    IF (SELECT COUNT(*) FROM @r) <> 1 OR (SELECT room_id FROM @r) <> @r102 THROW 50000, N''sadece 102 listelenmeli'', 1;
    IF (SELECT total_room_amount FROM @r) <> 5000 THROW 50000, N''aramada toplam 5000 olmalı'', 1;', NULL),
 (N'arama: süresi dolmuş PENDING engel değil',
  @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d3, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    UPDATE dbo.reservations SET hold_expires_at=DATEADD(minute,-1,SYSUTCDATETIME()) WHERE id=@id;
    DECLARE @r TABLE (room_id int, room_type_id int, room_type_code varchar(20), room_number varchar(10), nights int, total_room_amount decimal(12,2));
    INSERT INTO @r EXEC dbo.usp_find_available_rooms @h, NULL, @d1, @d3, 1;
    IF (SELECT COUNT(*) FROM @r) <> 2 THROW 50000, N''iki oda da listelenmeli'', 1;', NULL),
 (N'arama: kapasite filtresi',
  N'DECLARE @r TABLE (room_id int, room_type_id int, room_type_code varchar(20), room_number varchar(10), nights int, total_room_amount decimal(12,2));
    INSERT INTO @r EXEC dbo.usp_find_available_rooms @h, NULL, @d1, @d3, 3;
    IF EXISTS (SELECT 1 FROM @r) THROW 50000, N''3 kişilik oda olmamalı'', 1;', NULL),
 (N'resepsiyon kendi otelinde misafir adına',
  @hold + N'EXEC dbo.usp_create_reservation_hold @recU, @g, @t, @d1, @d2, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;
    IF (SELECT created_by_user_id FROM dbo.reservations WHERE id=@id) <> @recU THROW 50000, N''oluşturan resepsiyon olmalı'', 1;', NULL),
 -- Hatalar
 (N'kapasite aşımı',          @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d2, 3, @id OUTPUT, @code OUTPUT, @amt OUTPUT;', 51005),
 (N'geçmiş tarih',            @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @dm1, @d1, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;', 51010),
 (N'31 gece',                 @hold + N'EXEC dbo.usp_create_reservation_hold @u, @g, @t, @d1, @d32, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;', 51010),
 (N'misafir başkası adına',   @hold + N'EXEC dbo.usp_create_reservation_hold @u2, @g, @t, @d1, @d2, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;', 51007),
 (N'başka otelin resepsiyonu',@hold + N'EXEC dbo.usp_create_reservation_hold @recOtherU, @g, @t, @d1, @d2, 1, @id OUTPUT, @code OUTPUT, @amt OUTPUT;', 51007),
 (N'arama: ters tarih',       N'EXEC dbo.usp_find_available_rooms @h, NULL, @d3, @d1, 1;', 51010);

DECLARE @name nvarchar(100), @sql nvarchar(max), @expected int, @got int, @gotMsg nvarchar(400),
        @failures nvarchar(max) = N'', @count int = 0;
DECLARE @d date = CAST(dbo.fn_istanbul_now() AS date);
DECLARE @h int, @h2 int, @t int, @r101 int, @r102 int, @sp int, @g int, @u int, @g2 int, @u2 int,
        @s int, @recU int, @recOtherU int;

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql, expected FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql, @expected;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @count += 1;
    BEGIN TRANSACTION;

    -- Taban veri
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TS2',N'Test 2',N'Test',N'Adres',N'000',N't@test.local',N'Diğer otel');
    SET @h2 = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'STANDARD',N'Standart',2,N'x',1000);
    SET @t = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t,'101',1,'2026-01-01');
    SET @r101 = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t,'102',1,'2026-01-01');
    SET @r102 = SCOPE_IDENTITY();
    INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price)
        VALUES (@t,N'Test sezonu',DATEADD(day,10,@d),DATEADD(day,12,@d),1500);
    SET @sp = SCOPE_IDENTITY();
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
        VALUES (N'Deniz',N'Test','PASSPORT','DE',N'P601','1990-01-01',N'deniz@test.local');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'deniz@test.local','h','GUEST',@g);
    SET @u = SCOPE_IDENTITY();
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date)
        VALUES (N'Baran',N'Test','PASSPORT','DE',N'P602','1991-01-01');
    SET @g2 = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'baran@test.local','h','GUEST',@g2);
    SET @u2 = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'R',N'S','RECEPTION','2026-01-01');
    SET @s = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'rec1@test.local','h','RECEPTION',@s);
    SET @recU = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h2,N'R',N'D','RECEPTION','2026-01-01');
    SET @s = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'rec2@test.local','h','RECEPTION',@s);
    SET @recOtherU = SCOPE_IDENTITY();

    SET @got = NULL; SET @gotMsg = NULL;
    BEGIN TRY
        DECLARE @dm1 date = DATEADD(day,-1,@d), @d1 date = DATEADD(day,1,@d), @d2 date = DATEADD(day,2,@d),
                @d3 date = DATEADD(day,3,@d), @d9 date = DATEADD(day,9,@d), @d13 date = DATEADD(day,13,@d),
                @d32 date = DATEADD(day,32,@d);
        EXEC sp_executesql @sql,
            N'@h int, @t int, @r101 int, @r102 int, @sp int, @g int, @u int, @u2 int, @recU int, @recOtherU int,
              @dm1 date, @d1 date, @d2 date, @d3 date, @d9 date, @d13 date, @d32 date',
            @h, @t, @r101, @r102, @sp, @g, @u, @u2, @recU, @recOtherU,
            @dm1, @d1, @d2, @d3, @d9, @d13, @d32;
    END TRY
    BEGIN CATCH
        SET @got = ERROR_NUMBER();
        SET @gotMsg = ERROR_MESSAGE();   -- beklenmeyen hatada sebebi raporda görmek için
    END CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    -- İç procedure hata anında kendi ROLLBACK'ini yapmış olabilir; yine de açık transaction kalmasın.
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
    DECLARE @m nvarchar(2048) = LEFT(N'Arama/fiyat testi başarısız: ' + @failures, 2048);
    THROW 50000, @m, 1;
END

PRINT CONCAT(N'06_availability_and_pricing: ', @count, N' vaka tamam (sezon fiyatı, snapshot, oda seçimi, süre dolumu, yetki)');
GO
