/*
  bootstrap.sql — veritabanını ve migration geçmişi tablosunu hazırlar.
  Var olan veritabanını SİLMEZ; tekrar çalıştırılabilir.
  Çalıştırma: scripts/migrate.py tarafından master bağlantısıyla, sqlcmd değişkeni DbName ile.
*/
SET NOCOUNT ON;

IF DB_ID(N'$(DbName)') IS NULL
BEGIN
    DECLARE @sql nvarchar(400) = N'CREATE DATABASE ' + QUOTENAME(N'$(DbName)') + N' COLLATE Turkish_CI_AS';
    EXEC (@sql);
    PRINT N'Veritabanı oluşturuldu: $(DbName)';
END
ELSE
    PRINT N'Veritabanı zaten var: $(DbName)';
GO

ALTER DATABASE [$(DbName)] SET COMPATIBILITY_LEVEL = 160;
GO

USE [$(DbName)];
GO

IF OBJECT_ID(N'dbo.schema_migrations', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.schema_migrations (
        version    varchar(30)  NOT NULL CONSTRAINT PK_schema_migrations PRIMARY KEY,
        file_name  nvarchar(200) NOT NULL,
        applied_at datetime2(3) NOT NULL CONSTRAINT DF_schema_migrations_applied_at DEFAULT SYSUTCDATETIME()
    );
    PRINT N'schema_migrations oluşturuldu';
END
GO
