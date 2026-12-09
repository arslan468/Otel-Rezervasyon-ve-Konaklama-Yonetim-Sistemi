/*
================================================================================
  bootstrap.sql — VERİTABANINI VE MIGRATION GEÇMİŞİ TABLOSUNU HAZIRLAR
================================================================================
  NE YAPAR?
    1) AnadoluHotels veritabanı yoksa oluşturur (varsa DOKUNMAZ, asla silmez).
    2) Uyumluluk seviyesini 160'a (SQL Server 2022) ayarlar.
    3) dbo.schema_migrations tablosunu oluşturur: hangi V*.sql dosyasının uygulandığını tutar.

  NASIL ÇALIŞTIRILIR?
    Doğrudan değil, scripts/migrate.py bootstrap komutuyla. migrate.py bu dosyayı "master"
    veritabanına bağlanarak çalıştırır (çünkü hedef veritabanı henüz olmayabilir) ve
    $(DbName) yerine MSSQL_DB ortam değişkenindeki adı koyar (sqlcmd değişkeni).

  NEDEN Turkish_CI_AS?
    Collation (karşılaştırma kuralı) metinlerin nasıl sıralanıp karşılaştırılacağını belirler.
    Turkish: "ı/İ, ş, ğ" gibi harfler Türkçe alfabe sırasıyla sıralanır.
    CI (case-insensitive): "ayse@x.com" ile "AYSE@x.com" aynı kabul edilir -> e-posta
    benzersizliği büyük/küçük harf hilesiyle aşılamaz.
    AS (accent-sensitive): "ş" ile "s" farklıdır.

  NEDEN UYUMLULUK 160?
    GENERATE_SERIES (V001'de takvim üretimi) ve diğer SQL Server 2022 özellikleri bu
    seviyede çalışır. tests/00_smoke.sql bu ayarı doğrular.

  Tekrar çalıştırılabilir (idempotent): her adım "yoksa oluştur" mantığıyla yazıldı.
================================================================================
*/
SET NOCOUNT ON;  -- "1 row affected" mesajlarını kapatır, çıktı okunur kalsın

-- 1) Veritabanı: DB_ID adı verilen veritabanının kimliğini döndürür, yoksa NULL.
IF DB_ID(N'$(DbName)') IS NULL
BEGIN
    -- CREATE DATABASE doğrudan değişkenle yazılamadığı için dinamik SQL kullanılır.
    -- QUOTENAME adı köşeli paranteze alır; ad içinde özel karakter olsa bile güvenlidir.
    DECLARE @sql nvarchar(400) = N'CREATE DATABASE ' + QUOTENAME(N'$(DbName)') + N' COLLATE Turkish_CI_AS';
    EXEC (@sql);
    PRINT N'Veritabanı oluşturuldu: $(DbName)';
END
ELSE
    PRINT N'Veritabanı zaten var: $(DbName)';
GO

-- 2) Uyumluluk seviyesi: SQL Server 2022 = 160.
ALTER DATABASE [$(DbName)] SET COMPATIBILITY_LEVEL = 160;
GO

-- Sonraki komutlar hedef veritabanında çalışsın.
USE [$(DbName)];
GO

-- 3) Migration geçmişi tablosu. migrate.py her başarılı migration'dan sonra buraya
--    (aynı transaction içinde) bir satır ekler; "migrate" komutu bu listede olanları atlar.
IF OBJECT_ID(N'dbo.schema_migrations', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.schema_migrations (
        version    varchar(30)   NOT NULL CONSTRAINT PK_schema_migrations PRIMARY KEY, -- "V001"
        file_name  nvarchar(200) NOT NULL,                                             -- "V001__catalog.sql"
        applied_at datetime2(3)  NOT NULL CONSTRAINT DF_schema_migrations_applied_at DEFAULT SYSUTCDATETIME() -- uygulama anı (UTC)
    );
    PRINT N'schema_migrations oluşturuldu';
END
GO
