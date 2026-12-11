/*
================================================================================
  02_transaction_schema.sql — V002 İŞLEM TABLOLARININ TESTİ
================================================================================
  NE TEST EDİLİR?
    1) 12 işlem tablosunun gerçekten oluştuğu.
    2) Geçerli bir rezervasyon -> gece -> kilit -> konaklama -> hizmet -> ödeme -> temizlik
       zincirinin kabul edildiği (mutlu yol).
    3) Kurallara aykırı 16 kaydın veritabanı tarafından REDDEDİLDİĞİ.
       En önemlisi: aynı odanın aynı gecesine ikinci kilit (çift satış) reddedilir.

  NASIL ÇALIŞIR?
    Her deneme kendi transaction'ı içinde yapılır: önce geçerli taban veri kurulur,
    sonra hatalı INSERT/UPDATE denenir, en sonda her şey ROLLBACK edilir. Böylece test
    veritabanında hiçbir iz bırakmaz ve testler birbirini etkilemez.
    Hata bekleyen bir deneme HATA VERMEZSE adı biriktirilir ve en sonda THROW ile test
    düşürülür; migrate.py bunu "KALDI" olarak raporlar ve CI kırmızı olur.

  BAĞLANTI: scripts/migrate.py test  ->  CI'daki "SQL Server 2022 migration ve testler" işi.
================================================================================
*/
SET NOCOUNT ON;
-- XACT_ABORT OFF: Bir kısıt hatası transaction'ı otomatik öldürmesin; TRY/CATCH hatayı
-- yakalayıp "beklendiği gibi reddedildi" diye sayabilsin.
SET XACT_ABORT OFF;

-- -----------------------------------------------------------------------------
-- 1) Tablolar var mı?
-- -----------------------------------------------------------------------------
DECLARE @missing nvarchar(max) = NULL;
SELECT @missing = CONCAT(@missing, t.name, N' ')
FROM (VALUES (N'reservations'), (N'reservation_guests'), (N'reservation_nights'), (N'room_night_locks'),
             (N'stays'), (N'stay_services'), (N'stay_adjustments'), (N'payment_operations'),
             (N'payments'), (N'cleaning_tasks'), (N'audit_logs'), (N'email_outbox')) AS t(name)
WHERE OBJECT_ID(N'dbo.' + t.name, N'U') IS NULL;
IF @missing IS NOT NULL
BEGIN
    DECLARE @m1 nvarchar(2048) = N'Eksik tablo: ' + @missing;
    THROW 50000, @m1, 1;
END

-- -----------------------------------------------------------------------------
-- 2) Hata vermesi gereken denemeler
--    Her satır: (deneme adı, çalıştırılacak SQL). SQL içindeki @-değişkenler aşağıda
--    kurulan taban veriye işaret eder.
-- -----------------------------------------------------------------------------
DECLARE @cases TABLE (name nvarchar(100), sql nvarchar(max));
INSERT INTO @cases VALUES
 (N'giriş >= çıkış',
  N'INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id) VALUES (''T-2'',@g,@room,''2026-12-20'',''2026-12-20'',1,SYSUTCDATETIME(),@u)'),
 (N'30 geceden uzun',
  N'INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id) VALUES (''T-2'',@g,@room,''2026-12-01'',''2027-01-15'',1,SYSUTCDATETIME(),@u)'),
 (N'kişi sayısı 0',
  N'INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id) VALUES (''T-2'',@g,@room,''2026-12-20'',''2026-12-22'',0,SYSUTCDATETIME(),@u)'),
 (N'geçersiz durum',
  N'UPDATE dbo.reservations SET status=''BEKLEMEDE'' WHERE id=@res'),
 (N'onay zamanı olmadan CONFIRMED',
  N'UPDATE dbo.reservations SET status=''CONFIRMED'' WHERE id=@res'),
 (N'iptal zamanı olmadan CANCELLED',
  N'UPDATE dbo.reservations SET status=''CANCELLED'' WHERE id=@res'),
 (N'ÇİFT SATIŞ: aynı oda aynı gece ikinci kilit',
  N'INSERT dbo.room_night_locks(room_id,night_date,reservation_id) VALUES (@room,''2026-12-10'',@res2)'),
 (N'takvim dışı gece kilidi',
  N'INSERT dbo.room_night_locks(room_id,night_date,reservation_id) VALUES (@room,''2040-01-01'',@res)'),
 (N'aynı gecenin fiyatı iki kez',
  N'INSERT dbo.reservation_nights(reservation_id,night_date,unit_price) VALUES (@res,''2026-12-10'',500)'),
 (N'çıkış personelsiz check-out',
  N'UPDATE dbo.stays SET actual_check_out_at=SYSUTCDATETIME() WHERE id=@stay'),
 (N'gerekçesiz VOID hizmet',
  N'UPDATE dbo.stay_services SET status=''VOID'' WHERE stay_id=@stay'),
 (N'sıfır tutarlı ödeme',
  N'INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount) VALUES (@op,@pm,''CHARGE'',0)'),
 (N'asıl ödemesiz iade',
  N'INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount) VALUES (@op,@pm,''REFUND'',10)'),
 (N'gerçek (demo olmayan) ödeme',
  N'INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,is_demo) VALUES (@op,@pm,''CHARGE'',10,0)'),
 (N'aynı rezervasyona ikinci oda ödemesi',
  N'INSERT dbo.payment_operations(reservation_id,operation_type) VALUES (@res,''ROOM_PAYMENT'')'),
 (N'odada ikinci açık temizlik işi',
  N'INSERT dbo.cleaning_tasks(room_id,created_by_staff_id) VALUES (@room,@rec)');

DECLARE @name nvarchar(100), @sql nvarchar(max), @failures nvarchar(max) = N'', @raised bit;
DECLARE @h int, @rt int, @room int, @g int, @u int, @rec int, @hk int, @pm int, @es int,
        @res int, @res2 int, @stay int, @op int;

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name, sql FROM @cases;
OPEN c;
FETCH NEXT FROM c INTO @name, @sql;
WHILE @@FETCH_STATUS = 0
BEGIN
    BEGIN TRANSACTION;

    -- ---- Taban veri: geçerli bir otel, oda, misafir, personel, rezervasyon zinciri ----
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('TST',N'Test',N'Test',N'Adres',N'000',N't@test.local',N'Test oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price)
        VALUES (@h,'STANDARD',N'Standart',2,N'Test',1000);
    SET @rt = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@rt,'101',1,'2026-01-01');
    SET @room = SCOPE_IDENTITY();
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
        VALUES (N'Ayşe',N'Test','NATIONAL_ID','TR',N'10000000000','1990-01-01',N'ayse@test.local');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'ayse@test.local','h','GUEST',@g);
    SET @u = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'Re',N'Sepsiyon','RECEPTION','2026-01-01');
    SET @rec = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'Kat',N'Görevli','HOUSEKEEPING','2026-01-01');
    SET @hk = SCOPE_IDENTITY();
    INSERT dbo.payment_methods(code,name) VALUES ('TST_CASH',N'Nakit');
    SET @pm = SCOPE_IDENTITY();
    INSERT dbo.extra_services(hotel_id,code,name,unit_price) VALUES (@h,'BREAKFAST',N'Kahvaltı',250);
    SET @es = SCOPE_IDENTITY();

    -- Rezervasyon 1: 10–12 Aralık (2 gece), gece fiyatları ve kilitleri ile
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id)
        VALUES ('T-1',@g,@room,'2026-12-10','2026-12-12',2,DATEADD(minute,30,SYSUTCDATETIME()),@u);
    SET @res = SCOPE_IDENTITY();
    INSERT dbo.reservation_guests(reservation_id,guest_id,position) VALUES (@res,@g,1);
    INSERT dbo.reservation_nights(reservation_id,night_date,unit_price) VALUES (@res,'2026-12-10',1000),(@res,'2026-12-11',1000);
    -- room_night_locks satırları ELLE yazılmaz: V003'teki tr_reservations_inventory trigger'ı
    -- rezervasyon INSERT edildiği anda 10 ve 11 Aralık gecelerini otomatik kilitler.

    -- Rezervasyon 2: aynı oda, ÇAKIŞMAYAN tarih (14 Aralık). V003'ten beri çakışan bir
    -- rezervasyon zaten trigger'a takılır; burada çift satış denemesi "kilit tablosuna
    -- elle ikinci kilit" olarak yapılır ve PK'nin tek başına da koruduğu gösterilir.
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id)
        VALUES ('T-3',@g,@room,'2026-12-14','2026-12-15',1,DATEADD(minute,30,SYSUTCDATETIME()),@u);
    SET @res2 = SCOPE_IDENTITY();

    -- Oda ödemesi, konaklama, hizmet, açık temizlik işi
    INSERT dbo.payment_operations(reservation_id,operation_type) VALUES (@res,'ROOM_PAYMENT');
    SET @op = SCOPE_IDENTITY();
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount) VALUES (@op,@pm,'CHARGE',2000);
    INSERT dbo.stays(reservation_id,actual_check_in_at,check_in_staff_id) VALUES (@res,SYSUTCDATETIME(),@rec);
    SET @stay = SCOPE_IDENTITY();
    INSERT dbo.stay_services(stay_id,extra_service_id,quantity,unit_price,added_by_staff_id) VALUES (@stay,@es,2,250,@rec);
    INSERT dbo.cleaning_tasks(room_id,created_by_staff_id) VALUES (@room,@rec);

    -- ---- Hatalı denemeyi çalıştır: hata vermesi BEKLENİYOR ----
    SET @raised = 0;
    BEGIN TRY
        EXEC sp_executesql @sql,
            N'@room int, @g int, @u int, @rec int, @pm int, @res int, @res2 int, @stay int, @op int',
            @room, @g, @u, @rec, @pm, @res, @res2, @stay, @op;
    END TRY
    BEGIN CATCH
        SET @raised = 1;
    END CATCH

    -- Her durumda geri al: test veritabanında iz kalmaz.
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    IF @raised = 0 SET @failures += @name + N'; ';

    FETCH NEXT FROM c INTO @name, @sql;
END
CLOSE c;
DEALLOCATE c;

IF @failures <> N''
BEGIN
    DECLARE @m2 nvarchar(2048) = N'Reddedilmesi gereken işlem kabul edildi: ' + @failures;
    THROW 50000, @m2, 1;
END

-- -----------------------------------------------------------------------------
-- 3) Mutlu yol: tam bir konaklama döngüsü kabul edilmeli (sonra geri alınır)
--    rezervasyon -> onay -> check-in -> hizmet -> check-out -> temizlik bitti -> iade
-- -----------------------------------------------------------------------------
BEGIN TRANSACTION;
INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
    VALUES ('TS2',N'Test 2',N'Ankara',N'Adres',N'000',N't@test.local',N'Test');
SET @h = SCOPE_IDENTITY();
INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'DELUXE',N'Deluxe',3,N'x',2000);
SET @rt = SCOPE_IDENTITY();
INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@rt,'201',2,'2026-01-01');
SET @room = SCOPE_IDENTITY();
INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date)
    VALUES (N'Mehmet',N'Test','PASSPORT','DE',N'P123','1980-02-02');
SET @g = SCOPE_IDENTITY();
INSERT dbo.users(email,password_hash,role,guest_id) VALUES (N'mehmet@test.local','h','GUEST',@g);
SET @u = SCOPE_IDENTITY();
INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'R',N'S','RECEPTION','2026-01-01');
SET @rec = SCOPE_IDENTITY();
INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'K',N'G','HOUSEKEEPING','2026-01-01');
SET @hk = SCOPE_IDENTITY();
INSERT dbo.payment_methods(code,name) VALUES ('TST_CARD',N'Kart');
SET @pm = SCOPE_IDENTITY();

INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id)
    VALUES ('T-OK',@g,@room,'2026-12-20','2026-12-21',1,DATEADD(minute,30,SYSUTCDATETIME()),@u);
SET @res = SCOPE_IDENTITY();
UPDATE dbo.reservations SET status='CONFIRMED', confirmed_at=SYSUTCDATETIME() WHERE id=@res;
INSERT dbo.stays(reservation_id,actual_check_in_at,check_in_staff_id) VALUES (@res,SYSUTCDATETIME(),@rec);
SET @stay = SCOPE_IDENTITY();
UPDATE dbo.reservations SET status='CHECKED_IN' WHERE id=@res;
UPDATE dbo.stays SET actual_check_out_at=SYSUTCDATETIME(), check_out_staff_id=@rec WHERE id=@stay;
INSERT dbo.stay_adjustments(stay_id,code,amount,description,created_by_staff_id) VALUES (@stay,'LATE_CHECKOUT',4000,N'Geç çıkış',@rec);
-- Temizlik işi ELLE açılmaz: V007'deki tr_stays_room_status check-out anında açtı (oda CLEANING).
UPDATE dbo.cleaning_tasks SET status='DONE', assigned_staff_id=@hk, started_at=SYSUTCDATETIME(), completed_at=SYSUTCDATETIME() WHERE room_id=@room;
-- Temizlik bittiği için aynı odaya yeni açık iş açılabilmeli (filtered unique index)
INSERT dbo.cleaning_tasks(room_id,created_by_staff_id) VALUES (@room,@rec);
INSERT dbo.payment_operations(reservation_id,operation_type) VALUES (@res,'CHECKOUT');
SET @op = SCOPE_IDENTITY();
INSERT dbo.payments(operation_id,stay_id,payment_method_id,entry_type,amount,received_by_staff_id) VALUES (@op,@stay,@pm,'CHARGE',6000,@rec);
DECLARE @charge int = SCOPE_IDENTITY();
INSERT dbo.payments(operation_id,stay_id,payment_method_id,entry_type,amount,original_payment_id) VALUES (@op,@stay,@pm,'REFUND',100,@charge);
INSERT dbo.audit_logs(table_name,record_id,action,new_values,source) VALUES ('reservations',@res,'UPDATE',N'{"status":"COMPLETED"}','DATABASE');
INSERT dbo.email_outbox(reservation_id,event_type,recipient_email) VALUES (@res,'RESERVATION_CONFIRMED',N'mehmet@test.local');
UPDATE dbo.reservations SET status='COMPLETED' WHERE id=@res;
ROLLBACK TRANSACTION;

PRINT N'02_transaction_schema: 12 tablo, mutlu yol ve 16 kural ihlali denemesi (çift satış dahil) tamam';
GO
