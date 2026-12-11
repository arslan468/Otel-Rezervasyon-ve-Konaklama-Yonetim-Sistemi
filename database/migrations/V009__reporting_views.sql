/*
================================================================================
  V009__reporting_views.sql — OPERASYON VIEW'LARI VE DOLULUK / GELİR RAPORLARI
================================================================================
  NE YAPAR?
    VIEW'LAR (hocanın "en az 2 view" şartı; docs/project-contract.md bölüm 8.3):
      1) vw_today_arrivals_departures : resepsiyonun "bugün kim geliyor / kim çıkıyor" listesi.
      2) vw_room_operational_status   : her odanın anlık durumu, son temizlik zamanı, açık temizlik işi.
      3) vw_reservation_balance       : her rezervasyonun oda + hizmet + ek ücret toplamı, ödenen, kalan.
      4) vw_cleaning_durations        : biten temizlik işlerinin bekleme ve çalışma süreleri (dakika).
    RAPOR FONKSİYONLARI (bölüm 10'daki kesin tanımlar):
      5) fn_report_period             : bir dönem için doluluk %, net tahsilat, konaklama geliri, iptal oranı.
      6) fn_report_room_type_collection: dönemin net tahsilatı oda tipine göre.
      7) fn_report_top_services       : dönemde en çok kullanılan ek hizmetler.
    PROCEDURE'LER (yetki + doğrulama + sonuç):
      8) usp_report_period            : yönetici "dönem raporu" ekranı (3 sonuç kümesi).
      9) usp_report_monthly           : bir yılın 12 ayı, ay ay (grafik için).
  VIEW Mİ PROCEDURE MÜ?
    View parametre almaz, SELECT gibi okunur ve başka sorgularla JOIN'lenebilir: "şu an" durumunu
    gösteren listeler (bugünkü giriş/çıkış, oda durumu, bakiye) için idealdir. Rapor ise tarih
    aralığı ve otel PARAMETRESİ ister; parametreli ve JOIN'lenebilir olsun diye inline tablo
    fonksiyonu (TVF) yazdık. Yetki kontrolü ve tarih doğrulaması gereken API çağrıları ise
    procedure'den geçer (backend 11. gün: GET /api/v1/admin/reports/...).
  SAYILARIN ÇARPILMAMASI (en sık sorulan hoca sorusu)
    Bir rezervasyonun 2 ödemesi ve 3 hizmeti varsa ödemeler ile hizmetleri aynı JOIN'de
    toplamak 2 x 3 = 6 satır üretir ve SUM'lar katlanır. Burada her toplam AYRI bir alt sorguda
    (CROSS APPLY / CTE) hesaplanır, sonra tek satırda birleştirilir. tests/11 bunu kanıtlar.
  ZAMAN
    Olay zamanları UTC saklanır; rapor günleri İstanbul yerel günüdür (sabit UTC+3, V005
    fn_istanbul_now ile aynı varsayım). "Yerel gün [from, to)" aralığı UTC'ye çevrilirken
    sütuna değil SABİTLERE işlem yapılır: created_at >= DATEADD(hour, -3, from). Böylece
    sorgu "sargable" kalır, yani Efe'nin V010'daki created_at indeksleri kullanılabilir.
    (Sütunu fonksiyona sokmak, ör. CAST(DATEADD(hour, 3, created_at) AS date), indeksi işe yaramaz kılar.)
  HATA KODLARI: 51007 yetki (raporları yalnızca ADMIN görür), 51010 geçersiz tarih/otel.
  BAĞLANTILAR
    - V008 fn_stay_bill: konaklama geliri ve vw_reservation_balance aynı formülü kullanır.
    - V010 (Efe): bu sorguların kullandığı indeksler ve ölçümleri.
    - Test: database/tests/11_reports_views.sql. Demo veri: seed/002_demo_data.sql.
    - Frontend 10. gün: yönetici "Raporlar" sayfası (grafikler yalnızca bu sayıları çizer).
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) vw_today_arrivals_departures — bugünün beklenen girişleri ve çıkışları
--    ARRIVAL  : bugün giriş günü olan CONFIRMED rezervasyonlar (henüz check-in yapılmamış).
--    DEPARTURE: bugün çıkış günü olan ve konaklaması hâlâ açık CHECKED_IN rezervasyonlar.
--    planned_at_utc: giriş 14.00 (= 11.00 UTC), çıkış 12.00 (= 09.00 UTC) yerel saattir.
--    UNION ALL: iki liste ayrı sorgulardır; UNION (ALL'suz) gereksiz yere tekrar ayıklama yapardı.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_today_arrivals_departures
AS
SELECT rt.hotel_id, r.id AS reservation_id, r.reservation_code, rm.room_number,
       CONCAT(g.first_name, N' ', g.last_name)                    AS booker_name,
       CAST('ARRIVAL' AS varchar(10))                              AS event_type,
       DATEADD(hour, 11, CAST(r.check_in_date AS datetime2(3)))    AS planned_at_utc,
       r.status                                                    AS reservation_status
FROM dbo.reservations AS r
JOIN dbo.rooms        AS rm ON rm.id = r.room_id
JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
JOIN dbo.guests       AS g  ON g.id  = r.booker_guest_id
WHERE r.status = 'CONFIRMED'
  AND r.check_in_date = CAST(dbo.fn_istanbul_now() AS date)
UNION ALL
SELECT rt.hotel_id, r.id, r.reservation_code, rm.room_number,
       CONCAT(g.first_name, N' ', g.last_name),
       CAST('DEPARTURE' AS varchar(10)),
       DATEADD(hour, 9, CAST(r.check_out_date AS datetime2(3))),
       r.status
FROM dbo.reservations AS r
JOIN dbo.rooms        AS rm ON rm.id = r.room_id
JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
JOIN dbo.guests       AS g  ON g.id  = r.booker_guest_id
JOIN dbo.stays        AS s  ON s.reservation_id = r.id AND s.actual_check_out_at IS NULL
WHERE r.status = 'CHECKED_IN'
  AND r.check_out_date = CAST(dbo.fn_istanbul_now() AS date);
GO

-------------------------------------------------------------------------------
-- 2) vw_room_operational_status — oda durumu ekranı (resepsiyon "Odalar" sayfası)
--    last_cleaned_at: yalnızca DONE işlerin en son completed_at'ı (sözleşme 7.17).
--    open_cleaning_*: odada açık (completed_at NULL) iş; V002'deki filtered unique index
--    UX_cleaning_tasks_open_room bir odada en fazla bir açık iş olmasını garanti eder, bu
--    yüzden LEFT JOIN satır çoğaltmaz. Hiç temizlenmemiş oda da LEFT/OUTER APPLY ile görünür.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_room_operational_status
AS
SELECT rt.hotel_id, rm.id AS room_id, rm.room_number, rm.floor_number,
       rt.name            AS room_type_name,
       rm.status          AS room_status,
       lc.last_cleaned_at,
       oc.id              AS open_cleaning_task_id,
       oc.status          AS open_cleaning_status,
       oc.assigned_staff_id
FROM dbo.rooms      AS rm
JOIN dbo.room_types AS rt ON rt.id = rm.room_type_id
OUTER APPLY (SELECT MAX(ct.completed_at) AS last_cleaned_at
             FROM dbo.cleaning_tasks AS ct
             WHERE ct.room_id = rm.id AND ct.status = 'DONE') AS lc
LEFT JOIN dbo.cleaning_tasks AS oc ON oc.room_id = rm.id AND oc.completed_at IS NULL;
GO

-------------------------------------------------------------------------------
-- 3) vw_reservation_balance — rezervasyon bakiyesi (konaklaması olmayanlar dahil)
--    fn_stay_bill (V008) yalnızca konaklaması olan rezervasyon içindir; bu view her
--    rezervasyon için aynı formülü uygular. Konaklama yoksa hizmet ve ek ücret 0'dır.
--    Her toplam ayrı CROSS APPLY'da: JOIN çarpılması olmaz.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_reservation_balance
AS
SELECT r.id AS reservation_id, r.reservation_code, r.status, rt.hotel_id,
       ra.room_amount, sv.services_amount, ad.adjustments_amount,
       ra.room_amount + sv.services_amount + ad.adjustments_amount                    AS total_amount,
       pa.net_paid_amount,
       ra.room_amount + sv.services_amount + ad.adjustments_amount - pa.net_paid_amount AS balance_amount
FROM dbo.reservations AS r
JOIN dbo.rooms        AS rm ON rm.id = r.room_id
JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
CROSS APPLY (SELECT ISNULL(SUM(rn.unit_price), 0) AS room_amount
             FROM dbo.reservation_nights rn WHERE rn.reservation_id = r.id) AS ra
CROSS APPLY (SELECT ISNULL(SUM(ss.quantity * ss.unit_price), 0) AS services_amount
             FROM dbo.stays s JOIN dbo.stay_services ss ON ss.stay_id = s.id
             WHERE s.reservation_id = r.id AND ss.status = 'ACTIVE') AS sv
CROSS APPLY (SELECT ISNULL(SUM(sa.amount), 0) AS adjustments_amount
             FROM dbo.stays s JOIN dbo.stay_adjustments sa ON sa.stay_id = s.id
             WHERE s.reservation_id = r.id) AS ad
CROSS APPLY (SELECT ISNULL(SUM(CASE WHEN p.entry_type = 'CHARGE' THEN p.amount ELSE -p.amount END), 0) AS net_paid_amount
             FROM dbo.payment_operations po JOIN dbo.payments p ON p.operation_id = po.id
             WHERE po.reservation_id = r.id) AS pa;
GO

-------------------------------------------------------------------------------
-- 4) vw_cleaning_durations — temizlik süresi raporu (yalnızca DONE işler)
--    wait_minutes : misafir çıktıktan (iş açıldıktan) temizliğe başlanana kadar.
--    work_minutes : temizliğin kendisi. started_at boşsa (doğrudan DONE) NULL.
--    total_minutes: oda satışa kapalı kaldığı süre (çıkış -> AVAILABLE).
--    V007 trigger'ı işi açarken created_at = check-out zamanı yazdığı için bu ölçüm anlamlıdır.
-------------------------------------------------------------------------------
CREATE VIEW dbo.vw_cleaning_durations
AS
SELECT ct.id AS cleaning_task_id, rt.hotel_id, rm.room_number, ct.assigned_staff_id,
       CONCAT(st.first_name, N' ', st.last_name)                    AS assigned_staff_name,
       ct.created_at, ct.started_at, ct.completed_at,
       DATEDIFF(minute, ct.created_at, ct.started_at)               AS wait_minutes,
       DATEDIFF(minute, ct.started_at, ct.completed_at)             AS work_minutes,
       DATEDIFF(minute, ct.created_at, ct.completed_at)             AS total_minutes
FROM dbo.cleaning_tasks AS ct
JOIN dbo.rooms          AS rm ON rm.id = ct.room_id
JOIN dbo.room_types     AS rt ON rt.id = rm.room_type_id
LEFT JOIN dbo.staff     AS st ON st.id = ct.assigned_staff_id
WHERE ct.status = 'DONE';
GO

-------------------------------------------------------------------------------
-- 5) fn_report_period — dönem raporu (tek satır). @HotelId NULL = dört otelin toplamı.
--    Dönem [@FromDate, @ToDate) yerel günlerdir (bitiş günü HARİÇ).
--    capacity_room_nights : her gece, açılmış (opened_on <= gece) oda sayısının toplamı.
--                           Bakımdaki oda da sayılır: bugünkü oda durumu geçmiş raporu değiştirmesin.
--    occupied_room_nights : gerçek check-in ile check-out arasındaki geceler (çıkış günü hariç).
--                           Açık konaklama bugüne kadar (en çok planlanan son gece) sayılır.
--                           Erken çıkanın kullanılmayan geceleri dolu sayılmaz. DISTINCT oda+gece.
--    occupancy_pct        : dolu / kapasite x 100, 2 basamak; kapasite 0 ise 0.
--    net_collection       : dönemde gerçekleşen CHARGE - REFUND (nakit akışı; iade yapıldığı gün düşer).
--    stay_revenue         : dönemde check-out olmuş tamamlanmış konaklamaların hesap toplamı (fn_stay_bill).
--    cancellation_pct     : girişi dönemde olan (PENDING/EXPIRED hariç) rezervasyonlardan iptal oranı.
--                           NO_SHOW iptal değildir, ayrı sayılır.
--    Neden net tahsilat ile konaklama geliri ayrı? Biri paranın kasaya girdiği gün, diğeri
--    hizmetin verildiği dönemdir; ön ödeme ve iadeler yüzünden aynı ay için farklı çıkar.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_report_period(@HotelId int, @FromDate date, @ToDate date)
RETURNS TABLE
AS
RETURN
WITH
-- Yerel gün sınırlarının UTC karşılığı (sütun değil sabit dönüştürülür -> indeks kullanılabilir).
bounds AS (
    SELECT DATEADD(hour, -3, CAST(@FromDate AS datetime2(3))) AS from_utc,
           DATEADD(hour, -3, CAST(@ToDate   AS datetime2(3))) AS to_utc,
           CAST(dbo.fn_istanbul_now() AS date)                AS today),
cap AS (
    SELECT COUNT(*) AS capacity_room_nights
    FROM dbo.calendar_dates AS c
    JOIN dbo.rooms      AS rm ON rm.opened_on <= c.calendar_date
    JOIN dbo.room_types AS rt ON rt.id = rm.room_type_id
    WHERE c.calendar_date >= @FromDate AND c.calendar_date < @ToDate
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)),
occ AS (
    SELECT COUNT(*) AS occupied_room_nights
    FROM (SELECT DISTINCT r.room_id, c.calendar_date
          FROM dbo.stays        AS s
          JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
          JOIN dbo.rooms        AS rm ON rm.id = r.room_id
          JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
          CROSS JOIN bounds     AS b
          -- Dolu gece aralığı: [yerel giriş günü, bitiş). Bitiş: kapalıysa yerel çıkış günü;
          -- açıksa yarın (bugün dahil) ama planlanan çıkış gününü geçmez (LEAST, SQL Server 2022).
          JOIN dbo.calendar_dates AS c
               ON c.calendar_date >= CAST(DATEADD(hour, 3, s.actual_check_in_at) AS date)
              AND c.calendar_date <  CASE WHEN s.actual_check_out_at IS NOT NULL
                                          THEN CAST(DATEADD(hour, 3, s.actual_check_out_at) AS date)
                                          ELSE LEAST(DATEADD(day, 1, b.today), r.check_out_date) END
          WHERE c.calendar_date >= @FromDate AND c.calendar_date < @ToDate
            AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)) AS x),
col AS (
    SELECT ISNULL(SUM(CASE WHEN p.entry_type = 'CHARGE' THEN p.amount ELSE -p.amount END), 0) AS net_collection
    FROM dbo.payments           AS p
    JOIN dbo.payment_operations AS po ON po.id = p.operation_id
    JOIN dbo.reservations       AS r  ON r.id  = po.reservation_id
    JOIN dbo.rooms              AS rm ON rm.id = r.room_id
    JOIN dbo.room_types         AS rt ON rt.id = rm.room_type_id
    CROSS JOIN bounds           AS b
    WHERE p.created_at >= b.from_utc AND p.created_at < b.to_utc
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)),
rev AS (
    SELECT ISNULL(SUM(bill.total_amount), 0) AS stay_revenue
    FROM dbo.stays        AS s
    JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
    JOIN dbo.rooms        AS rm ON rm.id = r.room_id
    JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
    CROSS JOIN bounds     AS b
    CROSS APPLY dbo.fn_stay_bill(s.id) AS bill
    WHERE r.status = 'COMPLETED'
      AND s.actual_check_out_at >= b.from_utc AND s.actual_check_out_at < b.to_utc
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)),
can AS (
    SELECT COUNT(*)                                                   AS cohort_count,
           ISNULL(SUM(CASE WHEN r.status = 'CANCELLED' THEN 1 ELSE 0 END), 0) AS cancelled_count,
           ISNULL(SUM(CASE WHEN r.status = 'NO_SHOW'   THEN 1 ELSE 0 END), 0) AS no_show_count
    FROM dbo.reservations AS r
    JOIN dbo.rooms        AS rm ON rm.id = r.room_id
    JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
    WHERE r.check_in_date >= @FromDate AND r.check_in_date < @ToDate
      AND r.status NOT IN ('PENDING', 'EXPIRED')          -- hiç kesinleşmemiş blokajlar kohorta girmez
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId))
SELECT cap.capacity_room_nights,
       occ.occupied_room_nights,
       CAST(CASE WHEN cap.capacity_room_nights = 0 THEN 0
                 ELSE ROUND(100.0 * occ.occupied_room_nights / cap.capacity_room_nights, 2) END AS decimal(5,2)) AS occupancy_pct,
       col.net_collection,
       rev.stay_revenue,
       can.cohort_count,
       can.cancelled_count,
       can.no_show_count,
       CAST(CASE WHEN can.cohort_count = 0 THEN 0
                 ELSE ROUND(100.0 * can.cancelled_count / can.cohort_count, 2) END AS decimal(5,2))               AS cancellation_pct
FROM cap CROSS JOIN occ CROSS JOIN col CROSS JOIN rev CROSS JOIN can;
GO

-------------------------------------------------------------------------------
-- 6) fn_report_room_type_collection — "Oda tipine göre net tahsilat"
--    Dönemdeki ödeme hareketleri, rezervasyonun oda tipine göre gruplanır; ek hizmet ödemeleri
--    de o rezervasyonun tipine yazılır (sözleşme bölüm 10). Ödemesi olmayan tip listede yer almaz.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_report_room_type_collection(@HotelId int, @FromDate date, @ToDate date)
RETURNS TABLE
AS
RETURN
    SELECT rt.hotel_id, rt.id AS room_type_id, rt.code AS room_type_code, rt.name AS room_type_name,
           SUM(CASE WHEN p.entry_type = 'CHARGE' THEN p.amount ELSE -p.amount END) AS net_collection
    FROM dbo.payments           AS p
    JOIN dbo.payment_operations AS po ON po.id = p.operation_id
    JOIN dbo.reservations       AS r  ON r.id  = po.reservation_id
    JOIN dbo.rooms              AS rm ON rm.id = r.room_id
    JOIN dbo.room_types         AS rt ON rt.id = rm.room_type_id
    WHERE p.created_at >= DATEADD(hour, -3, CAST(@FromDate AS datetime2(3)))
      AND p.created_at <  DATEADD(hour, -3, CAST(@ToDate   AS datetime2(3)))
      AND (@HotelId IS NULL OR rt.hotel_id = @HotelId)
    GROUP BY rt.hotel_id, rt.id, rt.code, rt.name;
GO

-------------------------------------------------------------------------------
-- 7) fn_report_top_services — en çok kullanılan hizmetler
--    Dönemde served_at'ı olan ACTIVE tüketimler (VOID'ler sayılmaz). Tutar işlem anındaki
--    birim fiyatla (snapshot). Sıralamayı çağıran yapar (TVF içinde ORDER BY anlamsızdır):
--    ORDER BY total_quantity DESC, service_code.
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_report_top_services(@HotelId int, @FromDate date, @ToDate date)
RETURNS TABLE
AS
RETURN
    SELECT es.hotel_id, es.code AS service_code, es.name AS service_name,
           SUM(ss.quantity)                 AS total_quantity,
           SUM(ss.quantity * ss.unit_price) AS total_amount
    FROM dbo.stay_services  AS ss
    JOIN dbo.extra_services AS es ON es.id = ss.extra_service_id
    WHERE ss.status = 'ACTIVE'
      AND ss.served_at >= DATEADD(hour, -3, CAST(@FromDate AS datetime2(3)))
      AND ss.served_at <  DATEADD(hour, -3, CAST(@ToDate   AS datetime2(3)))
      AND (@HotelId IS NULL OR es.hotel_id = @HotelId)
    GROUP BY es.hotel_id, es.code, es.name;
GO

-------------------------------------------------------------------------------
-- Ortak yetki: raporları yalnızca aktif ADMIN (personel kaydı da aktif) görür.
-- Resepsiyon ve misafir 51007 alır (sözleşme bölüm 4 yetki tablosu: "Gelir/doluluk raporları").
-------------------------------------------------------------------------------
CREATE FUNCTION dbo.fn_is_report_admin(@ActorUserId int)
RETURNS bit
AS
BEGIN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM dbo.users u JOIN dbo.staff s ON s.id = u.staff_id
                             WHERE u.id = @ActorUserId AND u.role = 'ADMIN'
                               AND u.is_active = 1 AND s.is_active = 1)
                THEN 1 ELSE 0 END;
END;
GO

-------------------------------------------------------------------------------
-- 8) usp_report_period — dönem raporu ekranı
--    Sonuç kümeleri: (1) özet satırı, (2) oda tipine göre net tahsilat, (3) en çok kullanılan hizmetler.
--    Doğrulama: tarih boş olamaz, başlangıç < bitiş, en fazla 366 gün, otel varsa geçerli olmalı.
--    Okuma işlemidir; transaction açmaz.
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_report_period
    @ActorUserId int,
    @HotelId     int = NULL,
    @FromDate    date,
    @ToDate      date
AS
BEGIN
    SET NOCOUNT ON;

    IF dbo.fn_is_report_admin(@ActorUserId) = 0
        THROW 51007, N'Raporları yalnızca yönetici görebilir.', 1;
    IF @FromDate IS NULL OR @ToDate IS NULL OR @FromDate >= @ToDate
        THROW 51010, N'Geçersiz tarih aralığı (başlangıç bitişten önce olmalı).', 1;
    IF DATEDIFF(day, @FromDate, @ToDate) > 366
        THROW 51010, N'Rapor aralığı en fazla 366 gün olabilir.', 1;
    IF @HotelId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.hotels WHERE id = @HotelId)
        THROW 51010, N'Otel bulunamadı.', 1;

    SELECT @HotelId AS hotel_id, @FromDate AS from_date, @ToDate AS to_date, rp.*
    FROM dbo.fn_report_period(@HotelId, @FromDate, @ToDate) AS rp;

    SELECT * FROM dbo.fn_report_room_type_collection(@HotelId, @FromDate, @ToDate)
    ORDER BY net_collection DESC, room_type_code;

    SELECT * FROM dbo.fn_report_top_services(@HotelId, @FromDate, @ToDate)
    ORDER BY total_quantity DESC, service_code;
END;
GO

-------------------------------------------------------------------------------
-- 9) usp_report_monthly — aylık rapor (12 satır; grafik verisi)
--    GENERATE_SERIES(1, 12) (SQL Server 2022) ayları üretir; her ay için fn_report_period
--    CROSS APPLY ile çağrılır. Yani aylık rapor dönem raporuyla AYNI formüldür, ayrı yazılmadı.
--    Yıl, takvim tablosunun aralığında olmalı (V001: 2025–2031).
-------------------------------------------------------------------------------
CREATE PROCEDURE dbo.usp_report_monthly
    @ActorUserId int,
    @HotelId     int = NULL,
    @Year        int
AS
BEGIN
    SET NOCOUNT ON;

    IF dbo.fn_is_report_admin(@ActorUserId) = 0
        THROW 51007, N'Raporları yalnızca yönetici görebilir.', 1;
    IF @Year IS NULL OR @Year < 2025 OR @Year > 2031
        THROW 51010, N'Yıl 2025–2031 arasında olmalı.', 1;
    IF @HotelId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.hotels WHERE id = @HotelId)
        THROW 51010, N'Otel bulunamadı.', 1;

    SELECT m.value AS month_no, d.month_start, rp.*
    FROM GENERATE_SERIES(1, 12) AS m
    CROSS APPLY (SELECT DATEFROMPARTS(@Year, m.value, 1) AS month_start) AS d
    CROSS APPLY dbo.fn_report_period(@HotelId, d.month_start, DATEADD(month, 1, d.month_start)) AS rp
    ORDER BY m.value;
END;
GO
