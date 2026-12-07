/*
  00_smoke.sql — kurulumun temel kontrolü.
  Her test dosyası başarısızlıkta THROW eder; migrate.py test komutu bunu "KALDI" olarak raporlar.
*/
SET NOCOUNT ON;

IF CAST(SERVERPROPERTY('ProductMajorVersion') AS int) < 16
    THROW 50000, N'SQL Server 2022 (16.x) veya üstü gerekli', 1;

IF (SELECT compatibility_level FROM sys.databases WHERE name = DB_NAME()) <> 160
    THROW 50000, N'Uyumluluk seviyesi 160 olmalı', 1;

IF OBJECT_ID(N'dbo.schema_migrations', N'U') IS NULL
    THROW 50000, N'schema_migrations tablosu yok', 1;

-- Türkiye saati dönüşümü (view ve raporlar bunu kullanacak)
DECLARE @tr datetimeoffset = SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Turkey Standard Time';
IF DATEPART(TZOFFSET, @tr) <> 180
    THROW 50000, N'Turkey Standard Time +03:00 dönmedi', 1;

-- Transaction geri alma davranışı
CREATE TABLE #rollback_probe (id int);
BEGIN TRANSACTION;
INSERT INTO #rollback_probe VALUES (1);
ROLLBACK TRANSACTION;
IF EXISTS (SELECT 1 FROM #rollback_probe)
    THROW 50000, N'ROLLBACK beklenen şekilde çalışmadı', 1;

PRINT N'smoke: SQL Server ' + CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(30)) + N', uyumluluk 160, saat dilimi ve rollback tamam';
GO
