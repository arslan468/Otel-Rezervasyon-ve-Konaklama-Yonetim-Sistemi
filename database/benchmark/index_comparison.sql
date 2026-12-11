/*
================================================================================
  index_comparison.sql — İNDEKS ÖNCESİ / SONRASI ÖLÇÜMÜ (hocanın "indeks karşılaştırması" şartı)
================================================================================
  NE YAPAR?
    1) Ayrı bir veritabanı (AnadoluHotelsBenchmark) kurar. Asıl veritabanına dokunmaz: oradaki
       doğruluk indeksleri (PK/UNIQUE) ölçüm uğruna düşürülmez (sözleşme bölüm 8.4).
    2) reservations tablosunun ölçümde kullanılan sütunlarıyla aynı yapıda bench_reservations
       tablosu oluşturur ve 60.000 satır SABİT formülle doldurur (200 oda x 300 rezervasyon;
       her çalıştırmada aynı veri -> ölçümler karşılaştırılabilir).
       Neden asıl tablo değil? Asıl tabloda trigger'lar (kilit, audit) var; 60.000 satırı onlardan
       geçirmek dakikalar sürer ve ölçmek istediğimiz şey (indeksin okuma maliyetine etkisi)
       değişmez. Satır genişliği ve sütun tipleri asıl tabloyla aynıdır.
    3) İki sorguyu, indeks YOKKEN ve VARKEN 1 ısınma + 5 ölçüm çalıştırır:
         Q1 müsaitlik  : bir odanın verilen tarihlerle kesişen aktif rezervasyonu var mı?
                         -> IX_reservations_room_dates (V010 ile aynı tanım)
         Q2 misafir geçmişi: bir misafirin en yeni 20 rezervasyonu
                         -> IX_reservations_booker_created (V010 ile aynı tanım)
       Her ölçümde oturumun mantıksal okuma (logical reads), CPU (ms) ve geçen süre (mikrosaniye)
       farkı sys.dm_exec_requests'ten alınır; 5 ölçümün MEDYANI raporlanır.
    4) SET STATISTICS IO ON ile her sorgunun bir çalıştırmasının resmi "logical reads" mesajı da
       günlüğe düşer (sunumda ekran görüntüsü / karşılaştırma için).
    5) İndeksli okuma sayısı indekssizden küçük değilse THROW eder: yani bu betik aynı zamanda
       "indeks gerçekten kullanılıyor" testidir.
  NEDEN MANTIKSAL OKUMA?
    Süre (ms) makinenin o anki yüküne göre oynar; mantıksal okuma (8 KB'lık sayfa sayısı) ise
    aynı veri + aynı plan için sabittir. Hocaya gösterilecek asıl kanıt budur. 800 satırlık
    demo verisinde süre 0 ms çıkabileceği için 60.000 satır kullanılır; uydurma yüzde yazılmaz.
  ÇALIŞTIRMA
    python3 scripts/migrate.py benchmark   (CI her PR'da çalıştırır; sonuçlar iş günlüğünde)
    Sonuçların yorumu: docs/index-benchmark.md.
================================================================================
*/
SET NOCOUNT ON;

IF DB_ID(N'AnadoluHotelsBenchmark') IS NULL
    CREATE DATABASE AnadoluHotelsBenchmark;
GO
USE AnadoluHotelsBenchmark;
GO

-- Her çalıştırma temiz başlasın (tekrarlanabilir ölçüm).
DROP TABLE IF EXISTS dbo.bench_reservations;
GO

-- Asıl dbo.reservations ile aynı sütun tipleri (V002); CLUSTERED PK id üzerinde (asıl tablodaki gibi).
CREATE TABLE dbo.bench_reservations (
    id               int IDENTITY(1,1) NOT NULL CONSTRAINT PK_bench_reservations PRIMARY KEY,
    reservation_code varchar(20)  NOT NULL,
    booker_guest_id  int          NOT NULL,
    room_id          int          NOT NULL,
    check_in_date    date         NOT NULL,
    check_out_date   date         NOT NULL,
    party_size       tinyint      NOT NULL,
    status           varchar(20)  NOT NULL,
    hold_expires_at  datetime2(3) NOT NULL,
    created_by_user_id int        NOT NULL,
    created_at       datetime2(3) NOT NULL,
    cancellation_reason nvarchar(300) NULL
);
GO

-- 60.000 satır: oda r (1..200) için k = 0..299. Her rezervasyon 1–4 gece, aralarında 1 gün boşluk
-- (kesişme yok); 2026-01-01'den başlar. 5.000 misafir. Durum k'ya göre çeşitlenir.
INSERT INTO dbo.bench_reservations (reservation_code, booker_guest_id, room_id, check_in_date, check_out_date,
                                    party_size, status, hold_expires_at, created_by_user_id, created_at)
SELECT CONCAT('B-', r.value, '-', k.value),
       1 + (r.value * 37 + k.value * 11) % 5000,
       r.value,
       DATEADD(day, k.value * 6, '2026-01-01'),
       DATEADD(day, k.value * 6 + 1 + (r.value + k.value) % 4, '2026-01-01'),
       1 + (r.value + k.value) % 3,
       CASE k.value % 10 WHEN 3 THEN 'CANCELLED' WHEN 5 THEN 'EXPIRED' WHEN 7 THEN 'NO_SHOW' ELSE 'COMPLETED' END,
       DATEADD(minute, 30, DATEADD(day, k.value * 6 - 10, CAST('2026-01-01' AS datetime2(3)))),
       1,
       DATEADD(minute, (r.value * 13 + k.value * 7) % 1440, DATEADD(day, k.value * 6 - 10, CAST('2026-01-01' AS datetime2(3))))
FROM GENERATE_SERIES(1, 200) AS r
CROSS JOIN GENERATE_SERIES(0, 299) AS k;
GO

-- Ölçüm sonuçları: her sorgu x aşama x tekrar için bir satır.
DROP TABLE IF EXISTS #runs;
CREATE TABLE #runs (query_name varchar(30), phase varchar(10), run_no int,
                    logical_reads bigint, cpu_ms int, elapsed_us bigint);
GO

-------------------------------------------------------------------------------
-- Ölçüm yordamı (geçici procedure, oturum bitince silinir). Aynı sorgu metni ve aynı
-- parametreler hem indekssiz hem indeksli aşamada kullanılır.
--   run_no 0 = ısınma (sayfalar belleğe alınır, plan derlenir) -> medyana katılmaz.
--   Ölçüm, sorgudan hemen önce ve sonra sys.dm_exec_requests'teki oturum sayaçlarının farkıdır.
-------------------------------------------------------------------------------
CREATE PROCEDURE #measure @Phase varchar(10)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @i int = 0, @r0 bigint, @c0 int, @t0 datetime2(7), @x int;
    -- Sorgu parametreleri SABİT: oda 117, 2027-06-01..05 arası; misafir 2345.
    DECLARE @room int = 117, @in date = '2027-06-01', @out date = '2027-06-05', @guest int = 2345;
    DECLARE @top TABLE (id int);

    WHILE @i <= 5
    BEGIN
        -- Q1: müsaitlik (çakışma) — [check_in, check_out) aralıkları kesişiyor mu?
        SELECT @r0 = logical_reads, @c0 = cpu_time FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @t0 = SYSDATETIME();
        SELECT @x = COUNT(*)
        FROM dbo.bench_reservations
        WHERE room_id = @room AND check_in_date < @out AND check_out_date > @in
          AND status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED');
        INSERT INTO #runs
        SELECT 'Q1_musaitlik', @Phase, @i, logical_reads - @r0, cpu_time - @c0, DATEDIFF_BIG(microsecond, @t0, SYSDATETIME())
        FROM sys.dm_exec_requests WHERE session_id = @@SPID;

        -- Q2: misafir geçmişi — en yeni 20 rezervasyon.
        DELETE FROM @top;
        SELECT @r0 = logical_reads, @c0 = cpu_time FROM sys.dm_exec_requests WHERE session_id = @@SPID;
        SET @t0 = SYSDATETIME();
        INSERT INTO @top (id)
        SELECT TOP (20) id
        FROM dbo.bench_reservations
        WHERE booker_guest_id = @guest
        ORDER BY created_at DESC;
        INSERT INTO #runs
        SELECT 'Q2_misafir_gecmisi', @Phase, @i, logical_reads - @r0, cpu_time - @c0, DATEDIFF_BIG(microsecond, @t0, SYSDATETIME())
        FROM sys.dm_exec_requests WHERE session_id = @@SPID;

        SET @i += 1;
    END
END;
GO

-- ============ AŞAMA 1: indeks YOK (yalnızca clustered PK -> tablo taraması beklenir) ============
EXEC #measure 'indekssiz';
PRINT N'--- STATISTICS IO (indekssiz) ---';
SET STATISTICS IO ON;
DECLARE @x int;
SELECT @x = COUNT(*) FROM dbo.bench_reservations
WHERE room_id = 117 AND check_in_date < '2027-06-05' AND check_out_date > '2027-06-01'
  AND status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED');
SELECT TOP (20) @x = id FROM dbo.bench_reservations WHERE booker_guest_id = 2345 ORDER BY created_at DESC;
SET STATISTICS IO OFF;
GO

-- ============ AŞAMA 2: V010'daki tanımların aynısı ============
CREATE NONCLUSTERED INDEX IX_reservations_room_dates
    ON dbo.bench_reservations (room_id, check_in_date, check_out_date)
    INCLUDE (status, hold_expires_at);
CREATE NONCLUSTERED INDEX IX_reservations_booker_created
    ON dbo.bench_reservations (booker_guest_id, created_at DESC)
    INCLUDE (status, check_in_date, check_out_date, room_id);
GO

EXEC #measure 'indeksli';
PRINT N'--- STATISTICS IO (indeksli) ---';
SET STATISTICS IO ON;
DECLARE @x int;
SELECT @x = COUNT(*) FROM dbo.bench_reservations
WHERE room_id = 117 AND check_in_date < '2027-06-05' AND check_out_date > '2027-06-01'
  AND status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED');
SELECT TOP (20) @x = id FROM dbo.bench_reservations WHERE booker_guest_id = 2345 ORDER BY created_at DESC;
SET STATISTICS IO OFF;
GO

-- ============ SONUÇ: medyanlar (ısınma hariç 5 ölçüm) ============
-- PERCENTILE_CONT(0.5) = medyan; tek tük yavaş ölçüm ortalamayı bozar, medyanı bozmaz.
DECLARE @rows int = (SELECT COUNT(*) FROM dbo.bench_reservations);
DECLARE @pages bigint = (SELECT SUM(used_page_count) FROM sys.dm_db_partition_stats
                         WHERE object_id = OBJECT_ID(N'dbo.bench_reservations') AND index_id = 1);
PRINT CONCAT(N'BENCHMARK: ', @rows, N' satır, tablo (clustered) ', @pages, N' sayfa; 1 ısınma + 5 ölçüm, medyan');

DECLARE @med TABLE (query_name varchar(30), phase varchar(10), reads decimal(12,1), cpu decimal(12,1), elapsed decimal(14,1));
INSERT INTO @med
SELECT DISTINCT query_name, phase,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY logical_reads) OVER (PARTITION BY query_name, phase),
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY cpu_ms)        OVER (PARTITION BY query_name, phase),
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY elapsed_us)    OVER (PARTITION BY query_name, phase)
FROM #runs WHERE run_no > 0;

DECLARE @line nvarchar(400) = N'';
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT CONCAT(N'BENCHMARK ', query_name, N' | ', phase, N' | logical reads ', reads,
                  N' | CPU ms ', cpu, N' | süre µs ', elapsed)
    FROM @med ORDER BY query_name, phase DESC;
OPEN c;
FETCH NEXT FROM c INTO @line;
WHILE @@FETCH_STATUS = 0
BEGIN
    PRINT @line;
    FETCH NEXT FROM c INTO @line;
END
CLOSE c; DEALLOCATE c;

-- İndeks işe yaramıyorsa (okuma azalmadıysa) betik başarısız olsun.
IF EXISTS (SELECT 1 FROM @med a JOIN @med b ON b.query_name = a.query_name
           WHERE a.phase = 'indeksli' AND b.phase = 'indekssiz' AND a.reads >= b.reads)
    THROW 50000, N'Benchmark: indeksli sorgu daha az sayfa okumadı; indeks kullanılmıyor olabilir.', 1;
GO
