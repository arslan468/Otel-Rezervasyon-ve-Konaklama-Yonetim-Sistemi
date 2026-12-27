/*
================================================================================
  13_email_outbox.sql — E-POSTA KUYRUĞUNUN DURUM GEÇİŞLERİ (outbox deseni)
================================================================================
  NE TEST EDİLİR? Backend'deki EmailOutboxRepository'nin kullandığı SQL kalıplarının
  gerçek SQL Server'da beklendiği gibi davrandığı:
    1) Zamanı gelmiş PENDING satır "UPDATE TOP ... OUTPUT" ile PROCESSING olur ve id'si döner.
    2) Yeni sahiplenilmiş PROCESSING satır ikinci kez ALINMAZ (iki iş aynı e-postayı göndermez).
    3) 10 dakikadan eski PROCESSING (gönderim sırasında backend kapanmış) yeniden alınır.
    4) Henüz zamanı gelmemiş PENDING (next_attempt_at ileride) alınmaz: yeniden deneme beklemesi.
    5) 3 başarısız deneme -> FAILED; V002 CHECK attempts <= 3 dördüncüyü engeller.
    6) V002 CHECK: SENT durumunda sent_at boş olamaz.
  NEDEN BURADA? Java birim testleri (EmailOutboxJobTest) veritabanını taklit eder; sorgunun kendisi
  (READPAST, OUTPUT, DATEADD) ancak gerçek SQL Server'da doğrulanabilir. CI bu dosyayı da koşar.
  NASIL TEMİZ KALIR? Her şey bir dış transaction içinde; sonda ROLLBACK, tabloda iz kalmaz.
  NOT: Sahiplenme sorguları burada yalnız test satırına (@oid) daraltılır; seed verisinde başka
  PENDING satırlar olabilir ve test onlara dokunmamalıdır. Kalıbın geri kalanı backend ile aynıdır.
  BAĞLANTI: V002 email_outbox, V006 usp_pay_reservation, V010 IX_outbox_pending,
            backend EmailOutboxRepository + EmailOutboxJob, scripts/migrate.py test.
================================================================================
*/
SET NOCOUNT ON;
SET XACT_ABORT OFF;

DECLARE @errors nvarchar(max) = N'';
DECLARE @res int, @oid int, @n int, @got int;
DECLARE @claimed TABLE (id int);

BEGIN TRY
    BEGIN TRANSACTION;

    -- Kuyrukta satırı olmayan herhangi bir rezervasyon (UNIQUE(reservation_id, event_type) yüzünden).
    SELECT TOP (1) @res = r.id FROM dbo.reservations AS r
    WHERE NOT EXISTS (SELECT 1 FROM dbo.email_outbox AS o WHERE o.reservation_id = r.id)
    ORDER BY r.id;
    IF @res IS NULL THROW 50000, N'test için kuyruksuz rezervasyon bulunamadı', 1;

    -- next_attempt_at NEDEN varsayılana bırakılmıyor? Sütun datetime2(3), SYSUTCDATETIME() ise 7 haneli:
    -- varsayılan değer en yakın milisaniyeye YUVARLANIR ve "şimdi"den 0,5 ms'ye kadar ileride kalabilir.
    -- Satır hemen ardından sorgulanınca "zamanı gelmemiş" görünüp test arada bir haksız yere kalıyordu.
    -- 1 saniye öncesi, senaryonun istediği "zamanı gelmiş" durumunu kesin kurar. (Backend'i etkilemez:
    -- EmailOutboxJob aralıklarla çalışır, böyle bir satırı en geç bir sonraki turda alır.)
    INSERT INTO dbo.email_outbox (reservation_id, event_type, recipient_email, next_attempt_at)
    VALUES (@res, 'RESERVATION_CONFIRMED', N'outbox@test.local', DATEADD(second, -1, SYSUTCDATETIME()));
    SET @oid = SCOPE_IDENTITY();

    -- 1) Sahiplenme (backend claimDue ile aynı kalıp).
    UPDATE TOP (20) o
    SET status = 'PROCESSING', claimed_at = SYSUTCDATETIME()
    OUTPUT inserted.id INTO @claimed
    FROM dbo.email_outbox AS o WITH (READPAST, UPDLOCK, ROWLOCK)
    WHERE o.id = @oid
      AND ((o.status = 'PENDING' AND o.next_attempt_at <= SYSUTCDATETIME())
        OR (o.status = 'PROCESSING' AND o.claimed_at < DATEADD(minute, -10, SYSUTCDATETIME())));
    IF NOT EXISTS (SELECT 1 FROM @claimed WHERE id = @oid) SET @errors += N'1) PENDING satır alınmadı; ';
    IF (SELECT status FROM dbo.email_outbox WHERE id = @oid) <> 'PROCESSING' SET @errors += N'1) PROCESSING olmadı; ';

    -- 2) Aynı satır hemen tekrar alınmamalı.
    DELETE FROM @claimed;
    UPDATE TOP (20) o SET status = 'PROCESSING', claimed_at = SYSUTCDATETIME()
    OUTPUT inserted.id INTO @claimed
    FROM dbo.email_outbox AS o WITH (READPAST, UPDLOCK, ROWLOCK)
    WHERE o.id = @oid
      AND ((o.status = 'PENDING' AND o.next_attempt_at <= SYSUTCDATETIME())
        OR (o.status = 'PROCESSING' AND o.claimed_at < DATEADD(minute, -10, SYSUTCDATETIME())));
    IF EXISTS (SELECT 1 FROM @claimed) SET @errors += N'2) yeni PROCESSING satır ikinci kez alındı; ';

    -- 3) 11 dakika önce sahiplenilmiş gibi yap: takılmış sayılıp yeniden alınmalı.
    UPDATE dbo.email_outbox SET claimed_at = DATEADD(minute, -11, SYSUTCDATETIME()) WHERE id = @oid;
    DELETE FROM @claimed;
    UPDATE TOP (20) o SET status = 'PROCESSING', claimed_at = SYSUTCDATETIME()
    OUTPUT inserted.id INTO @claimed
    FROM dbo.email_outbox AS o WITH (READPAST, UPDLOCK, ROWLOCK)
    WHERE o.id = @oid
      AND ((o.status = 'PENDING' AND o.next_attempt_at <= SYSUTCDATETIME())
        OR (o.status = 'PROCESSING' AND o.claimed_at < DATEADD(minute, -10, SYSUTCDATETIME())));
    IF NOT EXISTS (SELECT 1 FROM @claimed) SET @errors += N'3) takılmış satır yeniden alınmadı; ';

    -- 4) İlk hata (backend markFailed): PENDING, attempts=1, 5 dk sonra. Hemen alınmamalı.
    UPDATE dbo.email_outbox
    SET status = 'PENDING', attempts = 1, last_error = N'test hatası', claimed_at = NULL,
        next_attempt_at = DATEADD(minute, 1 * 5, SYSUTCDATETIME())
    WHERE id = @oid AND status = 'PROCESSING';
    DELETE FROM @claimed;
    UPDATE TOP (20) o SET status = 'PROCESSING', claimed_at = SYSUTCDATETIME()
    OUTPUT inserted.id INTO @claimed
    FROM dbo.email_outbox AS o WITH (READPAST, UPDLOCK, ROWLOCK)
    WHERE o.id = @oid
      AND ((o.status = 'PENDING' AND o.next_attempt_at <= SYSUTCDATETIME())
        OR (o.status = 'PROCESSING' AND o.claimed_at < DATEADD(minute, -10, SYSUTCDATETIME())));
    IF EXISTS (SELECT 1 FROM @claimed) SET @errors += N'4) beklemedeki satır erken alındı; ';

    -- 5) Üçüncü hata -> FAILED; dördüncü deneme CHECK (attempts <= 3) ile reddedilmeli.
    UPDATE dbo.email_outbox SET status = 'FAILED', attempts = 3 WHERE id = @oid;
    IF (SELECT status FROM dbo.email_outbox WHERE id = @oid) <> 'FAILED' SET @errors += N'5) FAILED olmadı; ';
    SET @got = 0;
    BEGIN TRY
        UPDATE dbo.email_outbox SET attempts = 4 WHERE id = @oid;
    END TRY
    BEGIN CATCH
        SET @got = ERROR_NUMBER();   -- 547: CHECK kısıtı ihlali
    END CATCH
    IF @got <> 547 SET @errors += CONCAT(N'5) attempts=4 engellenmedi (', @got, N'); ');

    -- 6) SENT ama sent_at boş -> CHECK ihlali.
    SET @got = 0;
    BEGIN TRY
        UPDATE dbo.email_outbox SET status = 'SENT', sent_at = NULL WHERE id = @oid;
    END TRY
    BEGIN CATCH
        SET @got = ERROR_NUMBER();
    END CATCH
    IF @got <> 547 SET @errors += CONCAT(N'6) sent_at boş SENT engellenmedi (', @got, N'); ');

    -- Başarılı gönderim (backend markSent) kalıbı geçerli olmalı.
    UPDATE dbo.email_outbox SET status = 'SENT', sent_at = SYSUTCDATETIME(), last_error = NULL WHERE id = @oid;
    IF (SELECT status FROM dbo.email_outbox WHERE id = @oid) <> 'SENT' SET @errors += N'SENT olmadı; ';
END TRY
BEGIN CATCH
    SET @errors += CONCAT(N'beklenmeyen hata: ', ERROR_NUMBER(), N' ', ERROR_MESSAGE(), N'; ');
END CATCH

-- Test verisi bırakılmaz.
WHILE @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

IF @errors <> N''
BEGIN
    DECLARE @m nvarchar(2048) = LEFT(N'E-posta kuyruğu testi başarısız: ' + @errors, 2048);
    THROW 50000, @m, 1;
END

PRINT N'13_email_outbox: sahiplenme, tekrar alınmama, takılmış satır, bekleme, 3 deneme sınırı ve SENT kuralı tamam';
GO
