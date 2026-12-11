/*
================================================================================
  11_reports_views.sql — RAPOR VE VIEW DOĞRULUĞU (elle hesaplanmış küçük fixture)
================================================================================
  NE TEST EDİLİR? (V009)
    Fixture (tek transaction, sonunda ROLLBACK): 'RPT' oteli, 2 oda, dönem 1–3 Mart 2027 (2 gece).
      A: oda 101, 1 Mart giriş / 2 Mart çıkış, 1000 TL ön ödeme + 1 kahvaltı (300) + 1 VOID kahvaltı,
         check-out'ta 300 TL ödeme. => 2 ödeme + 1 aktif hizmet: JOIN çarpılması olursa 1300 yerine
         2600 / 1600 çıkardı.
      B: oda 102, 2–3 Mart, 1000 TL ödendi (28 Şubat 22.30 UTC = 1 Mart 01.30 İstanbul: saat dilimi
         sınırı), 500 TL iade, CANCELLED.
      C: oda 102, 2–3 Mart, PENDING (iptal oranı kohortuna girmez).
    ELLE HESAPLANAN BEKLENEN DEĞERLER (sözleşme bölüm 10):
      kapasite        = 2 oda x 2 gece             = 4
      dolu oda-gece   = A'nın 1 Mart gecesi         = 1   -> doluluk %25.00
      net tahsilat    = 1000 + 300 + 1000 - 500     = 1800
      konaklama geliri= A: 1000 oda + 300 hizmet    = 1300 (VOID hariç)
      iptal oranı     = kohort {A, B}, 1 iptal      = %50.00 (C PENDING, sayılmaz)
      oda tipi        = STANDARD 1800; en çok hizmet = BREAKFAST 1 adet, 300 TL
      aylık (Mart)    = kapasite 31 x 2 = 62, dolu 1 -> %1.61
    View'lar: bakiye (A: 1300 / 1300 / 0), oda durumu (temizlik öncesi/sonrası), temizlik süresi
    (60 / 90 / 150 dk), bugünkü giriş/çıkış (bugüne göre kurulan E ve F rezervasyonları).
    Yetki/doğrulama: resepsiyon 51007, ters tarih / 366 günden uzun / geçersiz yıl 51010.
    Demo verisi varsa: dört otelin son 60 günü için doluluk 0–100 arasında, dolu <= kapasite.
  BAĞLANTI: V009__reporting_views.sql, scripts/migrate.py test, CI.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT OFF;

DECLARE @errors nvarchar(max) = N'';
DECLARE @today date = CAST(dbo.fn_istanbul_now() AS date);
DECLARE @h int, @t int, @r1 int, @r2 int, @g int, @adminS int, @adminU int, @recS int, @recU int,
        @hkS int, @pm int, @es int, @a int, @b int, @c int, @e int, @f int, @stayA int, @stayE int,
        @op int, @ch int, @task int, @n int, @got int;

BEGIN TRANSACTION;
BEGIN TRY
    -- ---------------- Katalog ----------------
    INSERT dbo.hotels(code,name,city,address,phone,contact_email,description)
        VALUES ('RPT',N'Rapor Test',N'Test',N'Adres',N'000',N'r@rpt.test',N'Rapor fixture oteli');
    SET @h = SCOPE_IDENTITY();
    INSERT dbo.room_types(hotel_id,code,name,capacity,description,base_price) VALUES (@h,'STANDARD',N'Standart',2,N'x',1000);
    SET @t = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t,'101',1,'2026-01-01');
    SET @r1 = SCOPE_IDENTITY();
    INSERT dbo.rooms(room_type_id,room_number,floor_number,opened_on) VALUES (@t,'102',1,'2026-01-01');
    SET @r2 = SCOPE_IDENTITY();
    INSERT dbo.guests(first_name,last_name,document_type,document_country,document_number,birth_date,email)
        VALUES (N'Rapor',N'Misafir','PASSPORT','DE',N'P920','1990-01-01',N'misafir@rpt.test');
    SET @g = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'Y',N'M','MANAGER','2026-01-01');
    SET @adminS = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'admin@rpt.test','h','ADMIN',@adminS);
    SET @adminU = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'R',N'S','RECEPTION','2026-01-01');
    SET @recS = SCOPE_IDENTITY();
    INSERT dbo.users(email,password_hash,role,staff_id) VALUES (N'rec@rpt.test','h','RECEPTION',@recS);
    SET @recU = SCOPE_IDENTITY();
    INSERT dbo.staff(hotel_id,first_name,last_name,job_title,hire_date) VALUES (@h,N'K',N'G','HOUSEKEEPING','2026-01-01');
    SET @hkS = SCOPE_IDENTITY();
    INSERT dbo.payment_methods(code,name) VALUES ('RPT_CARD',N'Rapor kart');
    SET @pm = SCOPE_IDENTITY();
    INSERT dbo.extra_services(hotel_id,code,name,unit_price) VALUES (@h,'BREAKFAST',N'Kahvaltı',300);
    SET @es = SCOPE_IDENTITY();

    -- ---------------- A: tamamlanmış konaklama ----------------
    -- Geçmiş/gelecek tarihli sabit veri procedure'lerle kurulamaz (hold bugünden önceye izin
    -- vermez, check-in bugünü ister); demo seed'i gibi doğrudan yazılır, trigger'lar açık.
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id,created_at)
        VALUES ('RPT-A',@g,@r1,'2027-03-01','2027-03-02',1,'2027-02-20T10:30:00',@adminU,'2027-02-20T10:00:00');
    SET @a = SCOPE_IDENTITY();
    INSERT dbo.reservation_nights(reservation_id,night_date,unit_price) VALUES (@a,'2027-03-01',1000);
    INSERT dbo.payment_operations(reservation_id,operation_type,created_at) VALUES (@a,'ROOM_PAYMENT','2027-03-01T08:00:00');
    SET @op = SCOPE_IDENTITY();
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,created_at) VALUES (@op,@pm,'CHARGE',1000,'2027-03-01T08:00:00');
    UPDATE dbo.reservations SET status='CONFIRMED', confirmed_at='2027-03-01T08:00:00' WHERE id=@a;
    INSERT dbo.stays(reservation_id,actual_check_in_at,check_in_staff_id) VALUES (@a,'2027-03-01T11:00:00',@recS);
    SET @stayA = SCOPE_IDENTITY();
    UPDATE dbo.reservations SET status='CHECKED_IN' WHERE id=@a;
    INSERT dbo.stay_services(stay_id,extra_service_id,quantity,unit_price,served_at,added_by_staff_id)
        VALUES (@stayA,@es,1,300,'2027-03-01T17:00:00',@recS);
    INSERT dbo.stay_services(stay_id,extra_service_id,quantity,unit_price,served_at,added_by_staff_id,status,void_reason,voided_by_staff_id,voided_at)
        VALUES (@stayA,@es,1,300,'2027-03-01T17:05:00',@recS,'VOID',N'Yanlış giriş',@recS,'2027-03-01T17:06:00');
    UPDATE dbo.stays SET actual_check_out_at='2027-03-02T09:00:00', check_out_staff_id=@recS WHERE id=@stayA;
    INSERT dbo.payment_operations(reservation_id,operation_type,created_at) VALUES (@a,'CHECKOUT','2027-03-02T09:00:00');
    SET @op = SCOPE_IDENTITY();
    INSERT dbo.payments(operation_id,stay_id,payment_method_id,entry_type,amount,created_at) VALUES (@op,@stayA,@pm,'CHARGE',300,'2027-03-02T09:00:00');
    UPDATE dbo.reservations SET status='COMPLETED' WHERE id=@a;

    -- ---------------- B: ödenip iptal edilmiş ----------------
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id,created_at)
        VALUES ('RPT-B',@g,@r2,'2027-03-02','2027-03-03',1,'2027-02-28T23:00:00',@adminU,'2027-02-28T22:00:00');
    SET @b = SCOPE_IDENTITY();
    INSERT dbo.reservation_nights(reservation_id,night_date,unit_price) VALUES (@b,'2027-03-02',1000);
    INSERT dbo.payment_operations(reservation_id,operation_type,created_at) VALUES (@b,'ROOM_PAYMENT','2027-02-28T22:30:00');
    SET @op = SCOPE_IDENTITY();
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,created_at) VALUES (@op,@pm,'CHARGE',1000,'2027-02-28T22:30:00');
    SET @ch = SCOPE_IDENTITY();
    UPDATE dbo.reservations SET status='CONFIRMED', confirmed_at='2027-02-28T22:30:00' WHERE id=@b;
    INSERT dbo.payment_operations(reservation_id,operation_type,created_at) VALUES (@b,'CANCELLATION','2027-03-02T06:00:00');
    SET @op = SCOPE_IDENTITY();
    INSERT dbo.payments(operation_id,payment_method_id,entry_type,amount,original_payment_id,created_at)
        VALUES (@op,@pm,'REFUND',500,@ch,'2027-03-02T06:00:00');
    UPDATE dbo.reservations SET status='CANCELLED', cancelled_at='2027-03-02T06:00:00', cancellation_reason=N'Test' WHERE id=@b;

    -- ---------------- C: bekleyen blokaj (aynı oda/gece, B iptal olduğu için kilit boş) ----------------
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id,created_at)
        VALUES ('RPT-C',@g,@r2,'2027-03-02','2027-03-03',1,'2027-03-01T10:30:00',@adminU,'2027-03-01T10:00:00');
    SET @c = SCOPE_IDENTITY();

    -- ---------------- E ve F: bugüne göre (bugünkü giriş/çıkış view'u için) ----------------
    -- E: dün giriş yapmış, bugün çıkacak (oda 102, açık konaklama) -> DEPARTURE
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id,created_at)
        VALUES ('RPT-E',@g,@r2,DATEADD(day,-1,@today),@today,1,DATEADD(minute,30,SYSUTCDATETIME()),@adminU,SYSUTCDATETIME());
    SET @e = SCOPE_IDENTITY();
    UPDATE dbo.reservations SET status='CONFIRMED', confirmed_at=SYSUTCDATETIME() WHERE id=@e;
    INSERT dbo.stays(reservation_id,actual_check_in_at,check_in_staff_id) VALUES (@e,DATEADD(hour,11,CAST(DATEADD(day,-1,@today) AS datetime2(3))),@recS);
    SET @stayE = SCOPE_IDENTITY();
    UPDATE dbo.reservations SET status='CHECKED_IN' WHERE id=@e;
    -- F: bugün giriş yapacak onaylı rezervasyon (oda 101) -> ARRIVAL
    INSERT dbo.reservations(reservation_code,booker_guest_id,room_id,check_in_date,check_out_date,party_size,hold_expires_at,created_by_user_id,created_at)
        VALUES ('RPT-F',@g,@r1,@today,DATEADD(day,1,@today),1,DATEADD(minute,30,SYSUTCDATETIME()),@adminU,SYSUTCDATETIME());
    SET @f = SCOPE_IDENTITY();
    UPDATE dbo.reservations SET status='CONFIRMED', confirmed_at=SYSUTCDATETIME() WHERE id=@f;

    -- ================= 1) Dönem raporu =================
    IF NOT EXISTS (SELECT 1 FROM dbo.fn_report_period(@h, '2027-03-01', '2027-03-03')
                   WHERE capacity_room_nights = 4 AND occupied_room_nights = 1 AND occupancy_pct = 25.00
                     AND net_collection = 1800 AND stay_revenue = 1300
                     AND cohort_count = 2 AND cancelled_count = 1 AND no_show_count = 0 AND cancellation_pct = 50.00)
    BEGIN
        DECLARE @got1 nvarchar(400);
        SELECT @got1 = CONCAT(N'kapasite=', capacity_room_nights, N' dolu=', occupied_room_nights, N' %', occupancy_pct,
                              N' tahsilat=', net_collection, N' gelir=', stay_revenue, N' kohort=', cohort_count,
                              N' iptal=', cancelled_count, N' %', cancellation_pct)
        FROM dbo.fn_report_period(@h, '2027-03-01', '2027-03-03');
        SET @errors += CONCAT(N'dönem raporu yanlış (', @got1, N'); ');
    END

    -- Saat dilimi sınırı: B'nin ödemesi 28 Şubat 22.30 UTC = 1 Mart yerel; Şubat'a SAYILMAMALI.
    IF (SELECT net_collection FROM dbo.fn_report_period(@h, '2027-02-01', '2027-03-01')) <> 0
        SET @errors += N'1 Mart yerel saatli ödeme Şubat''a sayıldı; ';

    -- ================= 2) Oda tipi ve hizmet =================
    IF NOT EXISTS (SELECT 1 FROM dbo.fn_report_room_type_collection(@h, '2027-03-01', '2027-03-03')
                   WHERE room_type_code = 'STANDARD' AND net_collection = 1800)
        SET @errors += N'oda tipine göre tahsilat 1800 olmalı; ';
    IF NOT EXISTS (SELECT 1 FROM dbo.fn_report_top_services(@h, '2027-03-01', '2027-03-03')
                   WHERE service_code = 'BREAKFAST' AND total_quantity = 1 AND total_amount = 300)
        SET @errors += N'en çok hizmet: kahvaltı 1 adet / 300 olmalı (VOID hariç); ';

    -- ================= 3) Aylık rapor (procedure, INSERT ... EXEC ile yakalanır) =================
    DECLARE @monthly TABLE (month_no int, month_start date, capacity_room_nights int, occupied_room_nights int,
        occupancy_pct decimal(5,2), net_collection decimal(14,2), stay_revenue decimal(14,2), cohort_count int,
        cancelled_count int, no_show_count int, cancellation_pct decimal(5,2));
    INSERT INTO @monthly EXEC dbo.usp_report_monthly @adminU, @h, 2027;
    IF (SELECT COUNT(*) FROM @monthly) <> 12
        SET @errors += N'aylık rapor 12 satır olmalı; ';
    IF NOT EXISTS (SELECT 1 FROM @monthly WHERE month_no = 3 AND capacity_room_nights = 62
                   AND occupied_room_nights = 1 AND occupancy_pct = 1.61 AND net_collection = 1800)
        SET @errors += N'Mart: kapasite 62, dolu 1, %1.61, tahsilat 1800 olmalı; ';

    -- ================= 4) View'lar =================
    IF NOT EXISTS (SELECT 1 FROM dbo.vw_reservation_balance WHERE reservation_id = @a
                   AND room_amount = 1000 AND services_amount = 300 AND total_amount = 1300
                   AND net_paid_amount = 1300 AND balance_amount = 0)
        SET @errors += N'bakiye view''u A için 1300/1300/0 olmalı; ';

    -- Check-out sonrası oda 101: CLEANING, açık iş var, hiç temizlenmemiş.
    IF NOT EXISTS (SELECT 1 FROM dbo.vw_room_operational_status WHERE room_id = @r1
                   AND room_status = 'CLEANING' AND open_cleaning_task_id IS NOT NULL AND last_cleaned_at IS NULL)
        SET @errors += N'oda durumu view''u: 101 CLEANING + açık iş olmalı; ';
    SELECT @task = id FROM dbo.cleaning_tasks WHERE room_id = @r1 AND completed_at IS NULL;
    UPDATE dbo.cleaning_tasks SET status = 'DONE', assigned_staff_id = @hkS,
           started_at = '2027-03-02T10:00:00', completed_at = '2027-03-02T11:30:00'
    WHERE id = @task;
    IF NOT EXISTS (SELECT 1 FROM dbo.vw_room_operational_status WHERE room_id = @r1
                   AND room_status = 'AVAILABLE' AND open_cleaning_task_id IS NULL AND last_cleaned_at = '2027-03-02T11:30:00')
        SET @errors += N'oda durumu view''u: temizlik sonrası AVAILABLE ve son temizlik 11.30 olmalı; ';
    IF NOT EXISTS (SELECT 1 FROM dbo.vw_cleaning_durations WHERE cleaning_task_id = @task
                   AND wait_minutes = 60 AND work_minutes = 90 AND total_minutes = 150)
        SET @errors += N'temizlik süresi 60/90/150 dk olmalı; ';
    -- Hiç temizlenmemiş 102 de listede (LEFT JOIN / OUTER APPLY).
    IF NOT EXISTS (SELECT 1 FROM dbo.vw_room_operational_status WHERE room_id = @r2)
        SET @errors += N'temizlik kaydı olmayan oda view''da görünmeli; ';

    IF NOT EXISTS (SELECT 1 FROM dbo.vw_today_arrivals_departures WHERE reservation_id = @f AND event_type = 'ARRIVAL')
        SET @errors += N'F bugünkü girişlerde olmalı; ';
    IF NOT EXISTS (SELECT 1 FROM dbo.vw_today_arrivals_departures WHERE reservation_id = @e AND event_type = 'DEPARTURE')
        SET @errors += N'E bugünkü çıkışlarda olmalı; ';
    IF EXISTS (SELECT 1 FROM dbo.vw_today_arrivals_departures WHERE reservation_id IN (@a, @b, @c))
        SET @errors += N'bugüne ait olmayan rezervasyon giriş/çıkış listesinde; ';

    -- ================= 5) Yetki ve doğrulama =================
    SET @got = NULL;
    BEGIN TRY EXEC dbo.usp_report_period @recU, @h, '2027-03-01', '2027-03-03'; END TRY
    BEGIN CATCH SET @got = ERROR_NUMBER(); END CATCH
    IF ISNULL(@got, 0) <> 51007 SET @errors += CONCAT(N'resepsiyon raporu görmemeli (gelen ', ISNULL(@got, 0), N'); ');

    SET @got = NULL;
    BEGIN TRY EXEC dbo.usp_report_period @adminU, @h, '2027-03-03', '2027-03-01'; END TRY
    BEGIN CATCH SET @got = ERROR_NUMBER(); END CATCH
    IF ISNULL(@got, 0) <> 51010 SET @errors += CONCAT(N'ters tarih 51010 olmalı (gelen ', ISNULL(@got, 0), N'); ');

    SET @got = NULL;
    BEGIN TRY EXEC dbo.usp_report_period @adminU, NULL, '2027-01-01', '2028-02-01'; END TRY
    BEGIN CATCH SET @got = ERROR_NUMBER(); END CATCH
    IF ISNULL(@got, 0) <> 51010 SET @errors += CONCAT(N'366 günden uzun aralık 51010 olmalı (gelen ', ISNULL(@got, 0), N'); ');

    SET @got = NULL;
    BEGIN TRY EXEC dbo.usp_report_monthly @adminU, @h, 2040; END TRY
    BEGIN CATCH SET @got = ERROR_NUMBER(); END CATCH
    IF ISNULL(@got, 0) <> 51010 SET @errors += CONCAT(N'takvim dışı yıl 51010 olmalı (gelen ', ISNULL(@got, 0), N'); ');

    -- Başarılı çağrı hata vermemeli (3 sonuç kümesi döner; burada sadece hatasız çalıştığı kontrol edilir).
    SET @got = NULL;
    BEGIN TRY EXEC dbo.usp_report_period @adminU, @h, '2027-03-01', '2027-03-03'; END TRY
    BEGIN CATCH SET @got = ERROR_NUMBER(); END CATCH
    IF @got IS NOT NULL SET @errors += CONCAT(N'yönetici dönem raporu hata verdi (', @got, N'); ');
END TRY
BEGIN CATCH
    SET @errors += CONCAT(N'fixture/sorgu hatası: ', ERROR_NUMBER(), N' ', ERROR_MESSAGE(), N'; ');
END CATCH
WHILE @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

-- ================= 6) Demo verisi üzerinde akıl sağlığı kontrolü (rollback sonrası, salt okuma) =================
IF EXISTS (SELECT 1 FROM dbo.reservations WHERE reservation_code LIKE 'DEMO-%')
BEGIN
    DECLARE @from date = DATEADD(day, -60, @today), @to date = DATEADD(day, 1, @today);
    DECLARE @cap int, @occ int, @pct decimal(5,2), @col decimal(14,2), @rev decimal(14,2);
    SELECT @cap = capacity_room_nights, @occ = occupied_room_nights, @pct = occupancy_pct,
           @col = net_collection, @rev = stay_revenue
    FROM dbo.fn_report_period(NULL, @from, @to);
    IF @occ > @cap OR @pct < 0 OR @pct > 100 OR @occ = 0 OR @rev <= 0
        SET @errors += CONCAT(N'demo raporu tutarsız (kapasite ', @cap, N', dolu ', @occ, N', %', @pct, N'); ');
    PRINT CONCAT(N'11 demo son 60 gün (4 otel): kapasite ', @cap, N' oda-gece, dolu ', @occ, N', doluluk %', @pct,
                 N', net tahsilat ', @col, N', konaklama geliri ', @rev);
END

IF @errors <> N''
BEGIN
    DECLARE @m nvarchar(2048) = LEFT(N'Rapor/view testi başarısız: ' + @errors, 2048);
    THROW 50000, @m, 1;
END

PRINT N'11_reports_views: dönem/aylık rapor, oda tipi, hizmet, 4 view, yetki ve doğrulama tamam (doluluk %25, tahsilat 1800, gelir 1300, iptal %50)';
GO
