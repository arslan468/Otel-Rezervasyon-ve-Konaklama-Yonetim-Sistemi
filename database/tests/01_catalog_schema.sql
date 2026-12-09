/*
  01_catalog_schema.sql — V001 katalog tablolarının yapısını ve kısıtlarını doğrular.
  Kısıt denemeleri transaction içinde yapılır ve her zaman geri alınır; veri bırakmaz.

  NE YAPAR: 4 bölüm: (1) 12 tablonun varlığı, (2) calendar_dates takviminin tam kapsaması,
  (3) "kötü veri" denemeleri: her biri CHECK/UNIQUE/FK kısıtına TAKILMALI,
  (4) "iyi veri" denemesi: geçerli kayıtlar KABUL edilmeli.
  Bir şey beklenenden farklıysa THROW 50000 ile hata verilir; scripts/migrate.py test komutu
  sqlcmd -b ile çalıştığı için hata çıkış kodu 1 olur ve CI kırmızıya düşer.

  NEDEN: Kısıtlar "veritabanı seviyesinde iş kuralı"dır (hocanın en çok soracağı konu).
  Sadece yazmak yetmez; gerçekten çalıştıklarını bu test kanıtlar.

  BAĞLANTILAR: V001__catalog.sql (test edilen tablolar), .github/workflows/ci.yml (database işi),
  scripts/migrate.py test (database/tests klasöründeki .sql dosyalarını ad sırasıyla çalıştırır).
*/
-- NOCOUNT: "1 row affected" mesajlarını kapatır, test çıktısı okunur kalsın.
SET NOCOUNT ON;
-- XACT_ABORT OFF: Kısıt hatası transaction'ı otomatik öldürmesin; hatayı TRY/CATCH ile
-- yakalayıp "beklenen hata geldi" diye sayabilmemiz için kapalı tutulur.
SET XACT_ABORT OFF;

-- 1) Beklenen tablolar
-- VALUES ile sanal bir liste kurulur; OBJECT_ID(..., 'U') NULL dönen (yani olmayan)
-- tabloların adları CONCAT ile @missing'e eklenir. (STRING_AGG CI'da Msg 8116 verdiği için CONCAT.)
DECLARE @missing nvarchar(max) = NULL;
SELECT @missing = CONCAT(@missing, t.name, N' ')
FROM (VALUES (N'hotels'), (N'amenities'), (N'hotel_amenities'), (N'room_types'), (N'rooms'),
             (N'season_prices'), (N'guests'), (N'staff'), (N'users'), (N'extra_services'),
             (N'payment_methods'), (N'calendar_dates')) AS t(name)
WHERE OBJECT_ID(N'dbo.' + t.name, N'U') IS NULL;
IF @missing IS NOT NULL
BEGIN
    DECLARE @m1 nvarchar(2048) = N'Eksik tablo: ' + @missing;
    THROW 50000, @m1, 1;
END

-- 2) Takvim aralığı
-- calendar_dates, gece bazlı müsaitlik/fiyat sorgularında tarih üretmek için kullanılır.
-- Satır sayısı = iki tarih arası gün sayısı + 1 olmalı (her gün tam bir kez).
IF (SELECT COUNT(*) FROM dbo.calendar_dates) <> DATEDIFF(day, '2025-01-01', '2031-12-31') + 1
    THROW 50000, N'calendar_dates 2025-01-01..2031-12-31 aralığını tam kapsamıyor', 1;

-- 3) Kısıt denemeleri: her biri hata vermeli
-- @cases tablosu: (açıklama, çalıştırılacak SQL). SQL metinleri @h (otel), @rt (oda tipi),
-- @s (personel) parametrelerini kullanır; sp_executesql ile bu değerler aktarılır.
-- Her satır hangi kısıtı hedefliyor: KING -> CK_room_types_code, kapasite/fiyat -> CHECK > 0,
-- 'BOS' -> CK_rooms_status, aynı oda no -> UNIQUE, sezon tarihi -> start < end CHECK,
-- otelsiz resepsiyon -> staff otel kuralı, GUEST+staff_id -> CK_users_owner,
-- aynı e-posta/belge -> UNIQUE, negatif fiyat -> CHECK.
DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max));
INSERT INTO @cases VALUES
 (N'oda tipi kodu geçersiz',      N'INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,''KING'',N''x'',2,N''x'',100)'),
 (N'kapasite 0',                  N'INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,''STANDARD'',N''x'',0,N''x'',100)'),
 (N'temel fiyat 0',               N'INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,''STANDARD'',N''x'',2,N''x'',0)'),
 (N'oda durumu geçersiz',         N'INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on,status) VALUES (@rt,''999'',1,''2026-01-01'',''BOS'')'),
 (N'aynı tipte aynı oda no',      N'INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@rt,''101'',1,''2026-01-01'')'),
 (N'sezon başlangıç >= bitiş',    N'INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price) VALUES (@rt,N''x'',''2026-06-10'',''2026-06-10'',100)'),
 (N'resepsiyon otelsiz',          N'INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (NULL,N''a'',N''b'',''RECEPTION'',''2026-01-01'')'),
 (N'GUEST rolü staff_id ile',     N'INSERT dbo.users(email,password_hash,role,staff_id) VALUES (''x@test.local'',''h'',''GUEST'',@s)'),
 (N'aynı e-posta iki kullanıcı',  N'INSERT dbo.users(email,password_hash,role,staff_id) VALUES (''admin@test.local'',''h'',''ADMIN'',@s)'),
 (N'aynı kimlik belgesi',         N'INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date) VALUES (N''a'',N''b'',''NATIONAL_ID'',''TR'',N''10000000000'',''1990-01-01'')'),
 (N'hizmet fiyatı negatif',       N'INSERT dbo.extra_services(hotel_id,code,name,unit_price) VALUES (@h,''SPA'',N''Spa'',-5)');

DECLARE @name nvarchar(100), @sql nvarchar(max), @failures nvarchar(max) = N'';
-- Cursor ile vakalar tek tek gezilir. LOCAL: sadece bu batch'te görünür;
-- FAST_FORWARD: salt-okunur, ileri yönlü, en hafif cursor türü.
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql;
WHILE @@FETCH_STATUS = 0
BEGIN
    BEGIN TRANSACTION;
    -- Her denemeden önce geçerli bir taban veri kurulur
    DECLARE @h int, @rt int, @s int;
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price)
        VALUES (@h,'STANDARD',N'Standart',2,N'Test',1000);
    SET @rt = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@rt,'101',1,'2026-01-01');
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (NULL,N'Ad',N'Min','MANAGER','2026-01-01');
    SET @s = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES ('admin@test.local','h','ADMIN',@s);
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'Re',N'Sepsiyon','RECEPTION','2026-01-01');
    SET @s = SCOPE_IDENTITY();
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date)
        VALUES (N'Ayşe',N'Test','NATIONAL_ID','TR',N'10000000000','1990-01-01');

    -- @raised: deneme hata verdi mi? Vermediyse kısıt ÇALIŞMIYOR demektir -> @failures'a yazılır.
    DECLARE @raised bit;
    SET @raised = 0;
    BEGIN TRY
        EXEC sp_executesql @sql, N'@h int, @rt int, @s int', @h, @rt, @s;
    END TRY
    BEGIN CATCH
        SET @raised = 1;
    END CATCH
    -- XACT_STATE: 1 = aktif, -1 = bozulmuş (commit edilemez), 0 = yok. Her iki durumda da geri al;
    -- böylece taban veri ve deneme kalıcı olmaz, sonraki vaka temiz veritabanıyla başlar.
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    IF @raised = 0 SET @failures += @name + N'; ';
    FETCH NEXT FROM c INTO @name, @sql;
END
CLOSE c;
DEALLOCATE c;

IF @failures <> N''
BEGIN
    DECLARE @m2 nvarchar(2048) = N'Reddedilmesi gereken kayıt kabul edildi: ' + @failures;
    THROW 50000, @m2, 1;
END

-- 4) Geçerli kayıtlar kabul edilmeli (ve geri alınır)
-- Kısıtlar fazla katı olup doğru veriyi de reddetmesin diye "mutlu yol" denemesi.
-- Burada hata çıkarsa sqlcmd -b testi kırar. Sonda ROLLBACK: test veri bırakmaz.
BEGIN TRANSACTION;
DECLARE @h2 int, @rt2 int, @g int;
INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
    VALUES ('TS2',N'Test 2',N'Sivas',N'Adres',N'000',N't@test.local',N'Test');
SET @h2 = SCOPE_IDENTITY();
INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h2,'SUITE',N'Suit',4,N'x',3000);
SET @rt2 = SCOPE_IDENTITY();
INSERT dbo.season_prices(room_type_id,name,start_date,end_date,nightly_price) VALUES (@rt2,N'Yaz','2026-06-01','2026-09-01',4000);
INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
    VALUES (N'Ali',N'Veli','PASSPORT','DE',N'0012345','1985-05-05',N'ali@test.local');
SET @g = SCOPE_IDENTITY();
INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'ali@test.local','h','GUEST',@g);
ROLLBACK TRANSACTION;

PRINT N'01_catalog_schema: 12 tablo, takvim ve 11 kısıt denemesi tamam';
GO
