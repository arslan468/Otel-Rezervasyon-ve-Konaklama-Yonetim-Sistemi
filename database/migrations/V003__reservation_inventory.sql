/*
================================================================================
  V003__reservation_inventory.sql — ÇAKIŞMA (ÇİFT SATIŞ) TRIGGER'I
================================================================================
  NE YAPAR?
    reservations tablosuna tek bir AFTER INSERT, UPDATE trigger'ı ekler:
    tr_reservations_inventory. Bu trigger rezervasyonun her gecesini room_night_locks
    tablosuna "kilit" olarak yazar, artık gerekmeyen kilitleri siler ve aynı odanın
    aynı gecesi başka bir rezervasyona aitse işlemi okunur bir hatayla reddeder:
        THROW 51001, 'Oda bu tarihlerde dolu'
  NEDEN TRIGGER (Java'da if ile kontrol etmek yetmez mi)?
    1) Veriye sadece backend yazmıyor: SSMS'ten elle INSERT, seed betiği, ileride
       stored procedure'ler... Kural veritabanında olursa HİÇBİR yol onu atlayamaz.
    2) Java'da "önce SELECT ile boş mu bak, sonra INSERT et" yapılırsa iki kullanıcı
       aynı milisaniyede bakıp ikisi de "boş" görebilir (yarış durumu / race condition).
       Trigger aynı transaction içinde çalışır ve son güvence olarak
       room_night_locks'un PRIMARY KEY'i (room_id, night_date) vardır: aynı oda-gece
       ikinci kez yazılamaz, eşzamanlı ikinci istek PK ihlaliyle geri alınır.
    3) Trigger'ın kendi kontrolü (51001) ise hatayı OKUNUR yapar: kullanıcı/hoca
       "Violation of PRIMARY KEY..." yerine "Oda bu tarihlerde dolu" görür.
  TARİH ARALIĞI KURALI: [check_in_date, check_out_date)
    Giriş günü dahil, çıkış günü hariç. 10–13 Aralık rezervasyonu 10, 11, 12 Aralık
    gecelerini kilitler; 13 Aralık'ta aynı odaya başka misafir girebilir (komşu
    rezervasyonlar çakışmaz). Geceler calendar_dates tablosundan üretilir (V001).
  HANGİ DURUMLAR ODAYI TUTAR?
    Aktif: PENDING (ödeme bekliyor), CONFIRMED, CHECKED_IN, COMPLETED (geçmiş kayıt).
    Serbest bırakan: CANCELLED, EXPIRED, NO_SHOW -> kilitleri silinir, oda yeniden satılır.
  HATA KODLARI (docs/project-contract.md bölüm 9; backend 5./11. günde 409/400'e eşler)
    51001 çakışma: oda bu tarihlerde dolu
    51003 geçersiz durum geçişi (ör. CANCELLED -> CONFIRMED)
    51010 veri doğrulama: değiştirilemez alan, takvim dışı tarih, check-in sonrası oda/tarih değişimi
  NEDEN DELETE OLAYI YOK?
    Rezervasyon silinmez, iptal edilir (CANCELLED). Ayrıca room_night_locks ve
    reservation_nights tablolarının FK'si kilidi olan rezervasyonun silinmesini zaten
    engeller (FK kontrolü AFTER trigger'dan önce çalışır).
  BAĞLANTILAR
    - Tablolar: reservations, room_night_locks (V002), calendar_dates (V001).
    - Test: database/tests/04_reservation_overlap.sql (çakışma, komşu tarih, iptal, tarih değişimi).
    - 5. gün: usp_create_reservation_hold bu trigger'a güvenir; kendi içinde ayrıca kilit almaz.
    - 4. gün Efe: tr_reservations_audit (V004) aynı tabloya ayrı bir AFTER trigger'dır;
      görevler karışmasın diye çakışma ve log iki ayrı trigger'da tutuldu.
================================================================================
*/

CREATE TRIGGER dbo.tr_reservations_inventory
ON dbo.reservations
AFTER INSERT, UPDATE
AS
BEGIN
    -- "N rows affected" mesajları kapatılır; trigger'ın ürettiği bu mesajlar bazı
    -- istemcileri (JDBC) şaşırtabilir.
    SET NOCOUNT ON;

    -- UPDATE ... WHERE hiçbir satırı tutmadıysa da trigger bir kez çalışır.
    -- inserted boşsa yapacak iş yok.
    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    -- ÖNEMLİ: Trigger satır başına değil, KOMUT başına bir kez çalışır. Tek bir INSERT
    -- 10 rezervasyon ekleyebilir. Bu yüzden aşağıdaki her adım "SELECT @id = id FROM inserted"
    -- gibi tek satır varsayan kod yerine inserted/deleted üzerinden KÜME (set-based) çalışır.
    --   inserted: komuttan SONRAKİ satır değerleri (INSERT ve UPDATE'te dolu)
    --   deleted : komuttan ÖNCEKİ satır değerleri (yalnızca UPDATE'te dolu)

    ---------------------------------------------------------------------------
    -- 1) Değiştirilemez alanlar
    --    Rezervasyon kodu misafire verilen numaradır; rezervasyonu yapan misafir ve
    --    oluşturan kullanıcı ise geçmişin parçasıdır. Bunlar değişirse audit kaydı ve
    --    e-posta bilgisi anlamını yitirir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE i.reservation_code   <> d.reservation_code
           OR i.booker_guest_id    <> d.booker_guest_id
           OR i.created_by_user_id <> d.created_by_user_id)
        THROW 51010, N'Rezervasyon kodu, rezervasyonu yapan misafir ve oluşturan kullanıcı değiştirilemez.', 1;

    ---------------------------------------------------------------------------
    -- 2) Durum makinesi (state machine)
    --    Yeni rezervasyon her zaman PENDING doğar (ödeme bekler). Sonra yalnızca şu
    --    geçişlere izin verilir:
    --      PENDING    -> CONFIRMED (ödendi) | CANCELLED (iptal) | EXPIRED (süre doldu)
    --      CONFIRMED  -> CHECKED_IN (otele geldi) | CANCELLED | NO_SHOW (gelmedi)
    --      CHECKED_IN -> COMPLETED (check-out yapıldı)
    --    CANCELLED / EXPIRED / NO_SHOW / COMPLETED son durumlardır, geri dönülemez.
    --    Neden? Örneğin iptal edilip parası iade edilmiş bir rezervasyon tekrar
    --    CONFIRMED yapılırsa oda, ödeme ve kilit verisi birbiriyle çelişir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        LEFT JOIN deleted AS d ON d.id = i.id
        WHERE d.id IS NULL AND i.status <> 'PENDING')   -- d.id NULL => bu satır INSERT edildi
        THROW 51003, N'Yeni rezervasyon PENDING durumunda oluşturulmalıdır.', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE i.status <> d.status
          AND NOT EXISTS (
              -- İzin verilen geçişlerin listesi; VALUES ile sanal bir tablo kurulur.
              SELECT 1
              FROM (VALUES ('PENDING',    'CONFIRMED'),
                           ('PENDING',    'CANCELLED'),
                           ('PENDING',    'EXPIRED'),
                           ('CONFIRMED',  'CHECKED_IN'),
                           ('CONFIRMED',  'CANCELLED'),
                           ('CONFIRMED',  'NO_SHOW'),
                           ('CHECKED_IN', 'COMPLETED')) AS t(from_status, to_status)
              WHERE t.from_status = d.status AND t.to_status = i.status))
        THROW 51003, N'Geçersiz rezervasyon durum geçişi.', 1;

    ---------------------------------------------------------------------------
    -- 3) Oda ve tarih yalnızca misafir gelmeden önce (PENDING / CONFIRMED) değişebilir.
    --    Check-in yapıldıktan sonra oda/tarih değişirse stays, ödeme ve temizlik
    --    kayıtları yanlış odayı gösterir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted  AS d ON d.id = i.id
        WHERE (i.room_id <> d.room_id
               OR i.check_in_date  <> d.check_in_date
               OR i.check_out_date <> d.check_out_date)
          AND d.status NOT IN ('PENDING', 'CONFIRMED'))
        THROW 51010, N'Check-in yapılmış veya kapanmış rezervasyonun oda ve tarihleri değiştirilemez.', 1;

    ---------------------------------------------------------------------------
    -- 4) Takvim kontrolü
    --    Geceler calendar_dates'ten üretilir (2025-01-01 .. 2031-12-31). Takvimde
    --    olmayan bir gece varsa JOIN o geceyi sessizce düşürür ve rezervasyon EKSİK
    --    kilitlenirdi. Bunu önlemek için takvimden bulunan gece sayısı, iki tarih
    --    arasındaki gün farkına (DATEDIFF) eşit olmalı.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
          AND (SELECT COUNT(*)
               FROM dbo.calendar_dates AS c
               WHERE c.calendar_date >= i.check_in_date
                 AND c.calendar_date <  i.check_out_date)
              <> DATEDIFF(day, i.check_in_date, i.check_out_date))
        THROW 51010, N'Rezervasyon tarihleri takvim aralığının (2025-2031) dışında.', 1;

    ---------------------------------------------------------------------------
    -- 5) Artık gerekmeyen kilitleri serbest bırak
    --    a) Rezervasyon CANCELLED / EXPIRED / NO_SHOW olduysa: tüm geceleri boşalır,
    --       oda o tarihler için tekrar satılabilir.
    --    b) Oda değiştiyse: eski odadaki kilitler silinir (yenisi 7. adımda yazılır).
    --    c) Tarih kısaldı/kaydıysa: yeni aralığın dışında kalan geceler silinir.
    ---------------------------------------------------------------------------
    DELETE l
    FROM dbo.room_night_locks AS l
    JOIN inserted AS i ON i.id = l.reservation_id
    WHERE i.status NOT IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
       OR l.room_id    <> i.room_id
       OR l.night_date <  i.check_in_date
       OR l.night_date >= i.check_out_date;

    ---------------------------------------------------------------------------
    -- 6) ÇAKIŞMA KONTROLÜ (bu trigger'ın asıl görevi)
    --    Aktif her rezervasyonun her gecesi için: aynı odanın aynı gecesinde BAŞKA bir
    --    rezervasyonun kilidi var mı? Varsa 51001.
    --    WITH (UPDLOCK, HOLDLOCK): okunan kilit aralığı transaction bitene kadar
    --    kilitli tutulur (SERIALIZABLE davranış). Böylece kontrol ile 7. adımdaki INSERT
    --    arasında başka bir oturum araya giremez. Yine de bir yarış olursa PK son
    --    güvencedir: ikinci INSERT "PRIMARY KEY violation" ile reddedilir.
    ---------------------------------------------------------------------------
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.calendar_dates AS c
             ON  c.calendar_date >= i.check_in_date
             AND c.calendar_date <  i.check_out_date
        JOIN dbo.room_night_locks AS l WITH (UPDLOCK, HOLDLOCK)
             ON  l.room_id        = i.room_id
             AND l.night_date     = c.calendar_date
             AND l.reservation_id <> i.id          -- kendi kilidi çakışma sayılmaz
        WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED'))
        THROW 51001, N'Oda bu tarihlerde dolu', 1;

    -- Aynı komutla birden fazla rezervasyon eklendiyse, bunlar BİRBİRİYLE de
    -- çakışabilir (henüz hiçbirinin kilidi yok). Aynı oda-gece birden fazla satırda
    -- geçiyorsa yine 51001.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.calendar_dates AS c
             ON  c.calendar_date >= i.check_in_date
             AND c.calendar_date <  i.check_out_date
        WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
        GROUP BY i.room_id, c.calendar_date
        HAVING COUNT(*) > 1)
        THROW 51001, N'Oda bu tarihlerde dolu', 1;

    ---------------------------------------------------------------------------
    -- 7) Eksik kilitleri yaz
    --    Yeni rezervasyonun tüm geceleri; tarih uzadıysa/kaydıysa yeni geceler;
    --    oda değiştiyse yeni odanın geceleri. Zaten var olan kilit tekrar yazılmaz
    --    (NOT EXISTS), böylece durum değişikliği (PENDING -> CONFIRMED) gibi tarih/oda
    --    değiştirmeyen UPDATE'ler kilitlere dokunmaz.
    ---------------------------------------------------------------------------
    INSERT INTO dbo.room_night_locks (room_id, night_date, reservation_id)
    SELECT i.room_id, c.calendar_date, i.id
    FROM inserted AS i
    JOIN dbo.calendar_dates AS c
         ON  c.calendar_date >= i.check_in_date
         AND c.calendar_date <  i.check_out_date
    WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED')
      AND NOT EXISTS (
          SELECT 1
          FROM dbo.room_night_locks AS l
          WHERE l.reservation_id = i.id
            AND l.night_date     = c.calendar_date);
END;
GO
