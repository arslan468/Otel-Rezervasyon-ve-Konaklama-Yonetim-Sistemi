/*
================================================================================
  00_smoke.sql — KURULUMUN TEMEL "DUMAN" TESTİ
================================================================================
  NE TEST EDİLİR?
    Diğer testlerden önce ortamın doğru olduğunu kontrol eder. "Duman testi" adı
    elektronikten gelir: cihazı açınca duman çıkmıyorsa temel şeyler yerindedir.
      1) Sunucu SQL Server 2022 (sürüm 16) veya üstü mü?
      2) Veritabanı uyumluluk seviyesi 160 mı? (bootstrap.sql ayarlar)
      3) schema_migrations tablosu var mı? (bootstrap.sql oluşturur)
      4) "Turkey Standard Time" saat dilimi +03:00 dönüyor mu?
         Bugünkü giriş/çıkış view'u (8. gün) ve raporlar Türkiye saatini bununla bulur.
         Linux üzerindeki SQL Server'da Windows saat dilimi adlarının çalıştığını kanıtlar.
      5) ROLLBACK gerçekten geri alıyor mu? Check-out transaction'ı (7. gün) buna dayanır.

  NASIL ÇALIŞIR?
    Her kontrol başarısızlıkta THROW ile hata fırlatır. migrate.py (sqlcmd -b) bunu
    yakalar ve "KALDI" yazar; CI kırmızı olur. Hepsi geçerse son satırdaki PRINT görünür.
================================================================================
*/
SET NOCOUNT ON;

-- 1) Sunucu sürümü: ProductMajorVersion 16 = SQL Server 2022.
IF CAST(SERVERPROPERTY('ProductMajorVersion') AS int) < 16
    THROW 50000, N'SQL Server 2022 (16.x) veya üstü gerekli', 1;

-- 2) Uyumluluk seviyesi: sys.databases sistem görünümünden bu veritabanının ayarı okunur.
IF (SELECT compatibility_level FROM sys.databases WHERE name = DB_NAME()) <> 160
    THROW 50000, N'Uyumluluk seviyesi 160 olmalı', 1;

-- 3) Migration geçmişi tablosu.
IF OBJECT_ID(N'dbo.schema_migrations', N'U') IS NULL
    THROW 50000, N'schema_migrations tablosu yok', 1;

-- 4) Türkiye saati. AT TIME ZONE önce UTC olduğunu belirtir, sonra Türkiye'ye çevirir.
--    TZOFFSET dakika cinsinden fark verir: +03:00 = 180 dakika.
DECLARE @tr datetimeoffset = SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Turkey Standard Time';
IF DATEPART(TZOFFSET, @tr) <> 180
    THROW 50000, N'Turkey Standard Time +03:00 dönmedi', 1;

-- 5) Transaction geri alma: geçici tabloya (#) satır ekle, ROLLBACK yap, satır kalmamalı.
CREATE TABLE #rollback_probe (id int);
BEGIN TRANSACTION;
INSERT INTO #rollback_probe VALUES (1);
ROLLBACK TRANSACTION;
IF EXISTS (SELECT 1 FROM #rollback_probe)
    THROW 50000, N'ROLLBACK beklenen şekilde çalışmadı', 1;

PRINT N'smoke: SQL Server ' + CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(30)) + N', uyumluluk 160, saat dilimi ve rollback tamam';
GO
