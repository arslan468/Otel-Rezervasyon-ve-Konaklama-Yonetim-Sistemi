/*
================================================================================
  V004__audit_and_validation.sql — İŞLEM LOGU (IslemLog) VE DOĞRULAMA TRIGGER'LARI
================================================================================
  NE YAPAR? 5 trigger ekler:
    1) tr_reservations_audit     : reservations'taki her INSERT/UPDATE/DELETE'i audit_logs'a yazar.
    2) tr_payments_audit         : payments'taki her INSERT/UPDATE/DELETE'i audit_logs'a yazar.
    3) tr_payments_validate      : ödeme-konaklama eşleşmesi, iade kuralları, ödemenin değiştirilemezliği.
    4) tr_rooms_validate         : otel içinde oda numarası tekrarı ve rezervasyonu olan odanın değişmezliği.
    5) tr_season_prices_validate : aynı oda tipinde aktif sezon tarihlerinin çakışmaması.
  HOCANIN PDF'İ İLE BAĞLANTI
    PDF "IslemLog" tablosu ve "rezervasyon/ödeme işlemleri loglanmalı" şartı:
    audit_logs tablosu (V002) + bu dosyadaki iki audit trigger'ı.
  NEDEN LOG TRIGGER İLE (Java'da log yazmak yetmez mi)?
    Java yalnızca kendi yaptığı değişikliği loglar. Biri SSMS'ten elle UPDATE yaparsa
    Java'nın haberi olmaz. Trigger, değişiklik HANGİ yoldan gelirse gelsin çalışır.
    Ayrıca log, değişiklikle AYNI transaction'dadır: işlem geri alınırsa (ROLLBACK)
    logu da geri alınır; "olmamış bir değişikliğin logu" kalmaz.
  KİM YAPTI? (actor_user_id ve source)
    Trigger, değişikliği yapan uygulama kullanıcısını bilemez (veritabanına hep otel_app
    kullanıcısıyla bağlanılır). Bu yüzden backend her işlemden önce
        EXEC sp_set_session_context N'actor_user_id', <kullanıcı id>;
        EXEC sp_set_session_context N'source', 'API';
    çağıracak (9.–11. gün, ProcedureExecutor). Trigger bu değerleri SESSION_CONTEXT ile okur.
    Değer yoksa actor NULL, source 'DATABASE' olur (ör. SSMS'ten elle değişiklik).
  NE LOGLANIR, NE LOGLANMAZ?
    Rezervasyon: durum, oda, tarihler, kişi sayısı. Ödeme: işlem, tür, tutar, yöntem, konaklama.
    Kimlik belgesi, parola, e-posta, telefon gibi kişisel veriler log'a KOPYALANMAZ (KVKK).
    Değerler JSON metni olarak saklanır (FOR JSON PATH); CK_audit_logs_*_json kısıtı
    geçerli JSON olduğunu garanti eder.
  HATA KODLARI (docs/project-contract.md bölüm 9)
    51004 tutar: iade asıl ödemeyi aşıyor / iade CHARGE olmayan ya da başka rezervasyonun ödemesine bağlı
    51006 sezon: aynı oda tipinde aktif sezonlar kesişiyor
    51010 veri doğrulama: oda no tekrarı, kullanılan odanın değişimi, ödeme değişimi, yanlış konaklama
  BAĞLANTILAR
    - Tablolar: audit_logs, reservations, payments, payment_operations, stays (V002); rooms,
      room_types, season_prices (V001).
    - V003 tr_reservations_inventory ile aynı tabloda ayrı trigger: biri envanter, biri log.
    - Test: database/tests/05_audit_and_validation.sql.
    - Backend: işlem geçmişi ekranı ve /api/v1/audit-logs (12. gün) bu tabloyu okur.
================================================================================
*/

-------------------------------------------------------------------------------
-- 1) tr_reservations_audit — rezervasyon değişikliklerinin logu
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_reservations_audit
ON dbo.reservations
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Hiç satır etkilenmediyse log yazma (ör. WHERE hiçbir satırı tutmayan UPDATE).
    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    -- Değişikliği kim, hangi kanaldan yaptı? Backend bunları oturuma (session) yazar.
    -- TRY_CONVERT: değer yoksa veya dönüştürülemiyorsa hata vermek yerine NULL döner.
    DECLARE @actor  int         = TRY_CONVERT(int, SESSION_CONTEXT(N'actor_user_id'));
    DECLARE @source varchar(20) = TRY_CONVERT(varchar(20), SESSION_CONTEXT(N'source'));
    -- Bilinmeyen bir kaynak adı gelirse CHECK kısıtına takılıp asıl işlemi bozmasın:
    IF @source IS NULL OR @source NOT IN ('API', 'JOB', 'SEED', 'DATABASE')
        SET @source = 'DATABASE';

    -- inserted ile deleted'ı FULL OUTER JOIN ile birleştirerek işlem türü bulunur:
    --   ikisinde de var -> UPDATE, sadece inserted'ta -> INSERT, sadece deleted'ta -> DELETE.
    -- Tek INSERT ile 5 rezervasyon eklendiyse 5 log satırı yazılır (set-based).
    INSERT INTO dbo.audit_logs (table_name, record_id, action, old_values, new_values, actor_user_id, source)
    SELECT
        'reservations',
        COALESCE(i.id, d.id),
        CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'UPDATE'
             WHEN i.id IS NOT NULL THEN 'INSERT'
             ELSE 'DELETE' END,
        -- Eski değerler: sadece UPDATE/DELETE'te var. FOR JSON PATH satırı JSON nesnesine çevirir,
        -- WITHOUT_ARRAY_WRAPPER köşeli parantezi kaldırır, INCLUDE_NULL_VALUES NULL alanları da yazar.
        -- "WHERE d.id IS NOT NULL": INSERT'te deleted tarafı boştur; alt sorgu satır döndürmez
        -- ve sonuç NULL olur (içi null dolu bir JSON yerine hiç değer yazılmaz).
        (SELECT d.status, d.room_id, d.check_in_date, d.check_out_date, d.party_size
             WHERE d.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        -- Yeni değerler: sadece INSERT/UPDATE'te var.
        (SELECT i.status, i.room_id, i.check_in_date, i.check_out_date, i.party_size
             WHERE i.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        @actor,
        @source
    FROM inserted AS i
    FULL OUTER JOIN deleted AS d ON d.id = i.id;
END;
GO

-------------------------------------------------------------------------------
-- 2) tr_payments_audit — ödeme hareketlerinin logu
--    Aynı kalıp; loglanan alanlar ödemeye özgü. Ödemeler normalde değiştirilmez
--    (bkz. tr_payments_validate), tek izinli UPDATE stay_id'nin bağlanmasıdır; o da loglanır.
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_payments_audit
ON dbo.payments
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted) AND NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    DECLARE @actor  int         = TRY_CONVERT(int, SESSION_CONTEXT(N'actor_user_id'));
    DECLARE @source varchar(20) = TRY_CONVERT(varchar(20), SESSION_CONTEXT(N'source'));
    IF @source IS NULL OR @source NOT IN ('API', 'JOB', 'SEED', 'DATABASE')
        SET @source = 'DATABASE';

    INSERT INTO dbo.audit_logs (table_name, record_id, action, old_values, new_values, actor_user_id, source)
    SELECT
        'payments',
        COALESCE(i.id, d.id),
        CASE WHEN i.id IS NOT NULL AND d.id IS NOT NULL THEN 'UPDATE'
             WHEN i.id IS NOT NULL THEN 'INSERT'
             ELSE 'DELETE' END,
        (SELECT d.operation_id, d.entry_type, d.amount, d.payment_method_id, d.stay_id, d.original_payment_id
             WHERE d.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        (SELECT i.operation_id, i.entry_type, i.amount, i.payment_method_id, i.stay_id, i.original_payment_id
             WHERE i.id IS NOT NULL
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
        @actor,
        @source
    FROM inserted AS i
    FULL OUTER JOIN deleted AS d ON d.id = i.id;
END;
GO

-------------------------------------------------------------------------------
-- 3) tr_payments_validate — ödeme kuralları
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_payments_validate
ON dbo.payments
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- a) Ödeme kaydı değiştirilemez (muhasebe kuralı: yanlış ödeme silinmez/düzeltilmez,
    --    iade satırıyla dengelenir). TEK istisna: check-in'de ön ödemenin konaklamaya
    --    bağlanması, yani stay_id'nin NULL'dan bir değere geçmesi (docs/project-contract.md, payments bölümü).
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE i.operation_id      <> d.operation_id
           OR i.entry_type        <> d.entry_type
           OR i.amount            <> d.amount
           OR i.payment_method_id <> d.payment_method_id
           -- original_payment_id NULL olabilir; NULL karşılaştırması için ISNULL(..., 0)
           OR ISNULL(i.original_payment_id, 0) <> ISNULL(d.original_payment_id, 0)
           -- stay_id bir kez dolduysa artık değişemez/boşaltılamaz
           OR (d.stay_id IS NOT NULL AND (i.stay_id IS NULL OR i.stay_id <> d.stay_id)))
        THROW 51010, N'Ödeme kaydı değiştirilemez; düzeltme iade satırıyla yapılır.', 1;

    -- b) Ödeme bağlandığı konaklama, ödemenin rezervasyonuna ait olmalı.
    --    payments'ta reservation_id yok (3NF): rezervasyon payment_operations üzerinden bulunur.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.payment_operations AS po ON po.id = i.operation_id
        JOIN dbo.stays              AS s  ON s.id  = i.stay_id
        WHERE s.reservation_id <> po.reservation_id)
        THROW 51010, N'Ödeme başka bir rezervasyonun konaklamasına bağlanamaz.', 1;

    -- c) İade (REFUND) yalnızca AYNI rezervasyonun bir CHARGE satırına bağlanabilir.
    --    İadenin iadesi ya da başka misafirin ödemesinden iade yapılamaz.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.payment_operations AS po  ON po.id  = i.operation_id
        JOIN dbo.payments           AS o   ON o.id   = i.original_payment_id
        JOIN dbo.payment_operations AS opo ON opo.id = o.operation_id
        WHERE i.entry_type = 'REFUND'
          AND (o.entry_type <> 'CHARGE' OR opo.reservation_id <> po.reservation_id))
        THROW 51004, N'İade yalnızca aynı rezervasyonun bir tahsilatına bağlanabilir.', 1;

    -- d) Bir tahsilata yapılan iadelerin TOPLAMI tahsilat tutarını aşamaz.
    --    Toplam, tablodaki tüm iadelerden hesaplanır (AFTER trigger olduğu için yeni
    --    satırlar da tabloda); böylece iki ayrı küçük iadeyle sınırı aşmak da engellenir.
    IF EXISTS (
        SELECT 1
        FROM dbo.payments AS o
        WHERE o.id IN (SELECT i.original_payment_id FROM inserted AS i WHERE i.original_payment_id IS NOT NULL)
          AND o.amount < (SELECT SUM(r.amount)
                          FROM dbo.payments AS r
                          WHERE r.original_payment_id = o.id AND r.entry_type = 'REFUND'))
        THROW 51004, N'İade toplamı asıl ödeme tutarını aşamaz.', 1;
END;
GO

-------------------------------------------------------------------------------
-- 4) tr_rooms_validate — oda kuralları
--    rooms tablosunda hotel_id yok (3NF: otel oda tipinden bulunur). Bu yüzden
--    "aynı otelde aynı oda numarası olmasın" kuralı UNIQUE kısıtıyla yazılamaz
--    (UQ_rooms_type_number sadece aynı oda TİPİ içinde korur); trigger ile korunur.
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_rooms_validate
ON dbo.rooms
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- İlgili otellerin satırları UPDLOCK, HOLDLOCK ile kilitlenir. Böylece iki oturum aynı
    -- anda aynı otele "305" numaralı oda eklemeye çalışırsa ikincisi birincinin
    -- transaction'ı bitene kadar bekler ve aşağıdaki kontrol onun eklediği odayı görür.
    -- (Değişkene atama sadece kilidi almak için; değeri kullanılmıyor.)
    DECLARE @locked int;
    SELECT @locked = COUNT(*)
    FROM dbo.hotels AS h WITH (UPDLOCK, HOLDLOCK)
    WHERE h.id IN (SELECT rt.hotel_id FROM inserted AS i JOIN dbo.room_types AS rt ON rt.id = i.room_type_id);

    -- a) Aynı otelde (farklı tipte bile olsa) aynı numaralı ikinci oda olamaz.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.room_types AS rt  ON rt.id = i.room_type_id
        JOIN dbo.room_types AS rt2 ON rt2.hotel_id = rt.hotel_id        -- aynı otelin tüm tipleri
        JOIN dbo.rooms      AS r2  ON r2.room_type_id = rt2.id
                                  AND r2.room_number  = i.room_number
                                  AND r2.id          <> i.id)          -- kendisi hariç
        THROW 51010, N'Bu otelde aynı numaralı bir oda zaten var.', 1;

    -- b) Rezervasyonu olan odanın tipi ve numarası değiştirilemez. Değişirse eski
    --    rezervasyonlar ve fiyatlar başka tipte bir odayı göstermeye başlar.
    --    (Durum, kat, aktiflik gibi alanlar değişebilir.)
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE (i.room_type_id <> d.room_type_id OR i.room_number <> d.room_number)
          AND EXISTS (SELECT 1 FROM dbo.reservations AS r WHERE r.room_id = i.id))
        THROW 51010, N'Rezervasyonu olan odanın tipi veya numarası değiştirilemez.', 1;
END;
GO

-------------------------------------------------------------------------------
-- 5) tr_season_prices_validate — sezon çakışması
--    Aynı oda tipinde iki AKTİF sezon aynı geceyi kapsarsa o gecenin fiyatı belirsiz
--    olur (hangisi geçerli?). Aralıklar [start_date, end_date) yani bitiş günü hariç;
--    iki aralık kesişir <=> a.start < b.end VE b.start < a.end.
--    Pasif (is_active = 0) sezonlar kontrol dışıdır: eski bir sezon pasif yapılıp aynı
--    tarihlere yeni fiyat girilebilir.
-------------------------------------------------------------------------------
CREATE TRIGGER dbo.tr_season_prices_validate
ON dbo.season_prices
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- Parent oda tipi satırlarını kilitle: aynı tipe aynı anda sezon ekleyen iki oturum sıraya girer.
    DECLARE @locked int;
    SELECT @locked = COUNT(*)
    FROM dbo.room_types AS rt WITH (UPDLOCK, HOLDLOCK)
    WHERE rt.id IN (SELECT i.room_type_id FROM inserted AS i);

    -- AFTER trigger'da tablo yeni satırları da içerir; bu yüzden aynı INSERT ile eklenen
    -- iki sezon birbiriyle de karşılaştırılmış olur.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.season_prices AS s
             ON  s.room_type_id = i.room_type_id
             AND s.id          <> i.id
             AND s.is_active    = 1
             AND s.start_date   < i.end_date
             AND i.start_date   < s.end_date
        WHERE i.is_active = 1)
        THROW 51006, N'Bu oda tipinde aynı tarihleri kapsayan aktif bir sezon zaten var.', 1;
END;
GO
