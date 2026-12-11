/*
================================================================================
  12_indexes.sql — PERFORMANS İNDEKSLERİNİN VARLIĞI VE TANIMI
================================================================================
  NE TEST EDİLİR? (V010)
    1) 14 indeksin her biri doğru tabloda, NON-UNIQUE ve NONCLUSTERED olarak var.
    2) İlk anahtar sütunu beklenen sütun (indeksin hangi aramaya hizmet ettiğini belirler:
       anahtar sırası soldan sağa önemlidir).
    3) IX_reservations_expiry filtreli ve filtresi PENDING; DESC istenen sütunlar azalan sırada.
    Planlayıcının indeksi GERÇEKTEN kullandığı (okuma sayısının düştüğü) ise burada değil,
    database/benchmark/index_comparison.sql'de ölçülür; o betik okuma azalmazsa THROW eder.
  NEDEN? Biri ileride indeksi yanlışlıkla silerse veya anahtar sırasını değiştirirse (ör.
  (check_in_date, room_id)) sorgular sessizce yavaşlar; bu test PR'ı kırmızı yapar.
  BAĞLANTI: V010__performance_indexes.sql, docs/index-benchmark.md, CI.
================================================================================
*/
SET NOCOUNT ON;

-- Beklenen: indeks adı, tablo, ilk anahtar sütunu.
DECLARE @expected TABLE (index_name sysname, table_name sysname, first_key sysname);
INSERT INTO @expected VALUES
 ('IX_reservations_room_dates',     'reservations',   'room_id'),
 ('IX_reservations_booker_created', 'reservations',   'booker_guest_id'),
 ('IX_reservations_expiry',         'reservations',   'hold_expires_at'),
 ('IX_reservations_check_in',       'reservations',   'check_in_date'),
 ('IX_guests_email',                'guests',         'email'),
 ('IX_rooms_number',                'rooms',          'room_number'),
 ('IX_season_prices_type_dates',    'season_prices',  'room_type_id'),
 ('IX_payments_operation_date',     'payments',       'operation_id'),
 ('IX_payments_created_at',         'payments',       'created_at'),
 ('IX_stays_checkout',              'stays',          'actual_check_out_at'),
 ('IX_stay_services_stay',          'stay_services',  'stay_id'),
 ('IX_cleaning_room_completed',     'cleaning_tasks', 'room_id'),
 ('IX_outbox_pending',              'email_outbox',   'status'),
 ('IX_audit_logs_record',           'audit_logs',     'table_name');

DECLARE @errors nvarchar(max) = N'';

-- 1–2) Varlık, tür ve ilk anahtar sütunu (key_ordinal = 1).
SELECT @errors += CONCAT(e.index_name, N' eksik veya yanlış; ')
FROM @expected AS e
WHERE NOT EXISTS (
    SELECT 1
    FROM sys.indexes       AS i
    JOIN sys.index_columns AS ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.key_ordinal = 1
    JOIN sys.columns       AS c  ON c.object_id = ic.object_id AND c.column_id = ic.column_id
    WHERE i.name = e.index_name
      AND i.object_id = OBJECT_ID(N'dbo.' + e.table_name)
      AND i.type_desc = 'NONCLUSTERED' AND i.is_unique = 0
      AND c.name = e.first_key);

-- 3a) Filtreli indeks: yalnızca PENDING satırlar.
IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE name = 'IX_reservations_expiry' AND has_filter = 1
                 AND filter_definition LIKE '%status%PENDING%')
    SET @errors += N'IX_reservations_expiry PENDING filtresi yok; ';

-- 3b) Azalan sıralı sütunlar (en yeni kayıt önce).
IF NOT EXISTS (SELECT 1 FROM sys.index_columns ic JOIN sys.indexes i ON i.object_id = ic.object_id AND i.index_id = ic.index_id
               JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
               WHERE i.name = 'IX_reservations_booker_created' AND c.name = 'created_at' AND ic.is_descending_key = 1)
    SET @errors += N'IX_reservations_booker_created created_at DESC olmalı; ';

-- 3c) Müsaitlik indeksi kapsayıcı (covering) olmalı: status INCLUDE'da.
IF NOT EXISTS (SELECT 1 FROM sys.index_columns ic JOIN sys.indexes i ON i.object_id = ic.object_id AND i.index_id = ic.index_id
               JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
               WHERE i.name = 'IX_reservations_room_dates' AND c.name = 'status' AND ic.is_included_column = 1)
    SET @errors += N'IX_reservations_room_dates status INCLUDE olmalı; ';

IF @errors <> N''
BEGIN
    DECLARE @m nvarchar(2048) = LEFT(N'İndeks testi başarısız: ' + @errors, 2048);
    THROW 50000, @m, 1;
END

DECLARE @cnt int = (SELECT COUNT(*) FROM @expected);
PRINT CONCAT(N'12_indexes: ', @cnt, N' performans indeksi doğru tabloda, doğru anahtar sırasıyla; filtre ve DESC tamam');
GO
