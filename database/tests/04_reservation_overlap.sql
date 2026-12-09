/*
================================================================================
  04_reservation_overlap.sql — ÇAKIŞMA TRIGGER'ININ (tr_reservations_inventory) TESTİ
================================================================================
  NE TEST EDİLİR?
    A) Reddedilmesi gerekenler ve BEKLENEN HATA NUMARASI:
       - Aynı oda için aynı / kısmen kesişen / içeride kalan / dışını saran tarih -> 51001
       - Başka odadaki rezervasyonu dolu odaya taşımak (UPDATE)                   -> 51001
       - Tek INSERT ile aynı oda-geceye iki rezervasyon                            -> 51001
       - Takvim dışı tarih, değiştirilemez alan değişimi                          -> 51010
       - Yeni rezervasyonun PENDING dışında doğması, iptalden geri dönüş          -> 51003
    B) Kabul edilmesi gerekenler (ve sonuçlarının doğruluğu):
       - Komşu tarihler: çıkış günü = yeni giriş günü çakışma DEĞİLDİR ([giriş, çıkış))
       - Aynı tarihler farklı odada
       - Kilit sayısı = gece sayısı
       - İptal edilen rezervasyonun kilitleri silinir, oda aynı tarihlere tekrar satılır
       - Tarih değişikliğinde kilitler yeni tarihlere taşınır
       - Durum değişikliği (PENDING -> CONFIRMED) kilitlere dokunmaz
  NASIL ÇALIŞIR?
    Her vaka kendi transaction'ında: taban veri kurulur, vaka SQL'i çalışır, ROLLBACK.
    Hata bekleyen vakada ERROR_NUMBER() beklenen numarayla karşılaştırılır; yanlış
    numara da başarısızlıktır (ör. 51001 yerine PK hatası 2627 gelirse trigger'ın okunur
    kontrolü çalışmıyor demektir). Başarı bekleyen vaka kendi içinde sonucu kontrol eder
    ve yanlışsa THROW 50000 atar.
  BAĞLANTI: database/migrations/V003__reservation_inventory.sql,
            scripts/migrate.py test -> CI "SQL Server 2022 migration ve testler" işi.
================================================================================
*/
SET NOCOUNT ON;
-- XACT_ABORT OFF: hatayı TRY/CATCH ile yakalayıp numarasını okuyabilmek için.
-- (Trigger içinden atılan THROW yine de transaction'ı "commit edilemez" yapar;
--  CATCH sonrası XACT_STATE kontrolüyle geri alınır.)
SET XACT_ABORT OFF;

-- Vaka listesi: ad, çalıştırılacak SQL, beklenen hata numarası (NULL = başarılı olmalı).
-- SQL metinlerindeki parametreler: @r1 / @r2 (iki oda), @g (misafir), @u (kullanıcı),
-- @resA (taban rezervasyon: oda r1, 10-13 Aralık 2026, yani 10, 11, 12 gecesi).
DECLARE @ins nvarchar(400) =
    N'INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id) VALUES ';
DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max), expected int NULL);
INSERT INTO @cases VALUES
 -- A) Çakışmalar: hepsi 51001 vermeli
 (N'aynı oda aynı tarihler',          @ins + N'(''X-1'',@g,@r1,''2026-12-10'',''2026-12-13'',1,SYSUTCDATETIME(),@u)', 51001),
 (N'baştan kesişen (8-11)',           @ins + N'(''X-1'',@g,@r1,''2026-12-08'',''2026-12-11'',1,SYSUTCDATETIME(),@u)', 51001),
 (N'içeride kalan (11-12)',           @ins + N'(''X-1'',@g,@r1,''2026-12-11'',''2026-12-12'',1,SYSUTCDATETIME(),@u)', 51001),
 (N'sondan kesişen (12-15)',          @ins + N'(''X-1'',@g,@r1,''2026-12-12'',''2026-12-15'',1,SYSUTCDATETIME(),@u)', 51001),
 (N'dışını saran (5-20)',             @ins + N'(''X-1'',@g,@r1,''2026-12-05'',''2026-12-20'',1,SYSUTCDATETIME(),@u)', 51001),
 (N'başka odadan dolu odaya taşıma',
  @ins + N'(''X-1'',@g,@r2,''2026-12-10'',''2026-12-13'',1,SYSUTCDATETIME(),@u);
           UPDATE dbo.reservations SET room_id=@r1 WHERE reservation_code=''X-1''', 51001),
 (N'tek INSERT ile iki çakışan satır',
  @ins + N'(''X-1'',@g,@r2,''2026-12-20'',''2026-12-22'',1,SYSUTCDATETIME(),@u),
            (''X-2'',@g,@r2,''2026-12-21'',''2026-12-23'',1,SYSUTCDATETIME(),@u)', 51001),
 (N'onaylı rezervasyonla çakışma',
  N'UPDATE dbo.reservations SET status=''CONFIRMED'', confirmed_at=SYSUTCDATETIME() WHERE id=@resA; '
  + @ins + N'(''X-1'',@g,@r1,''2026-12-12'',''2026-12-14'',1,SYSUTCDATETIME(),@u)', 51001),
 -- A) Diğer kurallar
 (N'takvim dışı tarih (2035)',        @ins + N'(''X-1'',@g,@r1,''2035-01-01'',''2035-01-03'',1,SYSUTCDATETIME(),@u)', 51010),
 (N'rezervasyon kodu değiştirme',     N'UPDATE dbo.reservations SET reservation_code=''YENI'' WHERE id=@resA', 51010),
 (N'CONFIRMED olarak doğan rezervasyon',
  N'INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id,status,confirmed_at)
    VALUES (''X-1'',@g,@r2,''2026-12-10'',''2026-12-11'',1,SYSUTCDATETIME(),@u,''CONFIRMED'',SYSUTCDATETIME())', 51003),
 (N'iptalden CONFIRMED''a dönüş',
  N'UPDATE dbo.reservations SET status=''CANCELLED'', cancelled_at=SYSUTCDATETIME() WHERE id=@resA;
    UPDATE dbo.reservations SET status=''CONFIRMED'', confirmed_at=SYSUTCDATETIME() WHERE id=@resA', 51003),
 (N'PENDING''den doğrudan CHECKED_IN',
  N'UPDATE dbo.reservations SET status=''CHECKED_IN'', confirmed_at=SYSUTCDATETIME() WHERE id=@resA', 51003),

 -- B) Kabul edilmesi gerekenler (expected = NULL); her biri sonucunu kendisi doğrular
 (N'taban rezervasyonun 3 gece kilidi',
  N'IF (SELECT COUNT(*) FROM dbo.room_night_locks WHERE reservation_id=@resA AND room_id=@r1) <> 3
        THROW 50000, N''3 kilit bekleniyordu'', 1;', NULL),
 (N'komşu tarih: çıkış günü giriş (13-15)',
  @ins + N'(''X-1'',@g,@r1,''2026-12-13'',''2026-12-15'',1,SYSUTCDATETIME(),@u)', NULL),
 (N'komşu tarih: önceki gün çıkan (7-10)',
  @ins + N'(''X-1'',@g,@r1,''2026-12-07'',''2026-12-10'',1,SYSUTCDATETIME(),@u)', NULL),
 (N'aynı tarihler farklı oda',
  @ins + N'(''X-1'',@g,@r2,''2026-12-10'',''2026-12-13'',1,SYSUTCDATETIME(),@u)', NULL),
 (N'iptal kilitleri boşaltır ve oda yeniden satılır',
  N'UPDATE dbo.reservations SET status=''CANCELLED'', cancelled_at=SYSUTCDATETIME() WHERE id=@resA;
    IF EXISTS (SELECT 1 FROM dbo.room_night_locks WHERE reservation_id=@resA)
        THROW 50000, N''iptal sonrası kilit kalmış'', 1; '
  + @ins + N'(''X-1'',@g,@r1,''2026-12-10'',''2026-12-13'',1,SYSUTCDATETIME(),@u)', NULL),
 (N'tarih değişince kilitler taşınır',
  N'UPDATE dbo.reservations SET check_in_date=''2026-12-20'', check_out_date=''2026-12-22'' WHERE id=@resA;
    IF (SELECT COUNT(*) FROM dbo.room_night_locks WHERE reservation_id=@resA) <> 2
       OR (SELECT MIN(night_date) FROM dbo.room_night_locks WHERE reservation_id=@resA) <> ''2026-12-20''
        THROW 50000, N''kilitler yeni tarihlere taşınmadı'', 1;', NULL),
 (N'oda değişince kilitler yeni odaya geçer',
  N'UPDATE dbo.reservations SET room_id=@r2 WHERE id=@resA;
    IF EXISTS (SELECT 1 FROM dbo.room_night_locks WHERE reservation_id=@resA AND room_id=@r1)
       OR (SELECT COUNT(*) FROM dbo.room_night_locks WHERE reservation_id=@resA AND room_id=@r2) <> 3
        THROW 50000, N''kilitler yeni odaya geçmedi'', 1;', NULL),
 (N'durum değişikliği kilitlere dokunmaz',
  N'UPDATE dbo.reservations SET status=''CONFIRMED'', confirmed_at=SYSUTCDATETIME() WHERE id=@resA;
    IF (SELECT COUNT(*) FROM dbo.room_night_locks WHERE reservation_id=@resA) <> 3
        THROW 50000, N''onay sonrası kilit sayısı değişti'', 1;', NULL);

DECLARE @name nvarchar(100), @sql nvarchar(max), @expected int, @got int,
        @failures nvarchar(max) = N'', @count int = 0;
DECLARE @h int, @rt int, @r1 int, @r2 int, @g int, @u int, @resA int;

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql, expected FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql, @expected;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @count += 1;
    BEGIN TRANSACTION;

    -- Taban veri: 1 otel, 1 oda tipi, 2 oda, 1 misafir + kullanıcı, 1 rezervasyon (A).
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price)
        VALUES (@h,'STANDARD',N'Standart',2,N'Test',1000);
    SET @rt = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@rt,'901',9,'2026-01-01');
    SET @r1 = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@rt,'902',9,'2026-01-01');
    SET @r2 = SCOPE_IDENTITY();
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date)
        VALUES (N'Can',N'Test','NATIONAL_ID','TR',N'19999999990','1990-01-01');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'can@test.local','h','GUEST',@g);
    SET @u = SCOPE_IDENTITY();
    -- Rezervasyon A: oda 901, [10 Aralık, 13 Aralık) => 10, 11, 12 gecesi kilitlenir (trigger).
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id)
        VALUES ('A-1',@g,@r1,'2026-12-10','2026-12-13',2,DATEADD(minute,30,SYSUTCDATETIME()),@u);
    SET @resA = SCOPE_IDENTITY();

    SET @got = NULL;
    BEGIN TRY
        EXEC sp_executesql @sql, N'@r1 int, @r2 int, @g int, @u int, @resA int', @r1, @r2, @g, @u, @resA;
    END TRY
    BEGIN CATCH
        SET @got = ERROR_NUMBER();   -- gelen hatanın numarası (51001, 51003, 2627 ...)
    END CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;   -- her vaka iz bırakmadan geri alınır

    -- Beklenen ile gelen aynı değilse vakayı başarısız say ve ne geldiğini yaz.
    -- ISNULL(..., 0): "hata yok" durumunu 0 olarak karşılaştırmak için.
    IF ISNULL(@got, 0) <> ISNULL(@expected, 0)
        SET @failures += CONCAT(@name, N' (beklenen ', ISNULL(@expected, 0), N', gelen ', ISNULL(@got, 0), N'); ');

    FETCH NEXT FROM c INTO @name, @sql, @expected;
END
CLOSE c;
DEALLOCATE c;

IF @failures <> N''
BEGIN
    DECLARE @m nvarchar(2048) = N'Çakışma testi başarısız: ' + @failures;
    THROW 50000, @m, 1;
END

PRINT CONCAT(N'04_reservation_overlap: ', @count, N' vaka tamam (çakışma 51001, durum 51003, doğrulama 51010, komşu tarih ve kilit taşıma)');
GO
