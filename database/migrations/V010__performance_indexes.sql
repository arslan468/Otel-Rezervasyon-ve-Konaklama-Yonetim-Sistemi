/*
================================================================================
  V010__performance_indexes.sql — PERFORMANS (ARAMA) İNDEKSLERİ
================================================================================
  NE YAPAR?
    Sık çalışan sorguların (müsaitlik, misafir geçmişi, süresi dolan blokajlar, raporlar,
    oda/temizlik ekranları, e-posta kuyruğu) tabloyu baştan sona taramasını (scan) önleyen
    NON-UNIQUE indeksleri ekler. Doğruluk sağlayan PK/UNIQUE indeksler V001/V002'de zaten var;
    burada yalnızca HIZ için olanlar var (docs/project-contract.md bölüm 8.4).
  İNDEKS NEDİR? (sözlü sınav için kısa cevap)
    Kitabın sonundaki "dizin" gibi: anahtar sütuna göre SIRALI bir B-ağacı. SQL Server aranan
    değeri ağaçta birkaç sayfa okuyarak bulur (seek); indeks yoksa tüm sayfaları okur (scan).
    Bedeli: her INSERT/UPDATE/DELETE indeksleri de günceller ve disk alanı harcar. Bu yüzden
    "her sütuna indeks" değil, gerçekten kullanılan sorgulara göre seçildi.
  TERİMLER
    - Anahtar sütunlar (parantez içi): sıralama ve arama bunlara göre; SOLDAN SAĞA önemlidir.
      (room_id, check_in_date) indeksi "room_id = 5" aramasında işe yarar, yalnızca
      "check_in_date = ..." aramasında yaramaz.
    - INCLUDE: yaprak düzeyine eklenen ama sıralamaya katılmayan sütunlar. Sorgunun ihtiyaç
      duyduğu her sütun indekste varsa tabloya geri dönülmez ("covering index", key lookup yok).
    - Filtered index (WHERE ...): yalnızca koşulu sağlayan satırları içerir; küçük ve ucuzdur.
      IX_reservations_expiry yalnızca PENDING satırları tutar (tablonun çok küçük bir kısmı).
    - DESC: en yeni kayıtlar önce isteniyorsa sıralama maliyeti kalkar.
  ÖLÇÜM
    database/benchmark/index_comparison.sql: ayrı AnadoluHotelsBenchmark veritabanında 60.000
    satırlık sentetik tabloda, indeks yokken ve varken 1 ısınma + 5 ölçüm; medyan mantıksal
    okuma, CPU ve süre. Sonuçlar ve yorum: docs/index-benchmark.md. CI her PR'da yeniden ölçer.
  BAĞLANTILAR
    - V005/V006: usp_find_available_rooms, usp_create_reservation_hold, usp_expire_reservations.
    - V009 (Alp): fn_report_period ve view'lar (sargable tarih filtreleri bu indeksleri kullanır).
    - Test: database/tests/12_indexes.sql (indekslerin varlığı ve anahtar sırası).
================================================================================
*/

-- 1) Müsaitlik / çakışma: "bu odanın bu tarihlerle kesişen rezervasyonu var mı?"
--    room_id eşitlik, tarih aralık koşulu: eşitlik sütunu ÖNCE gelir. status ve hold_expires_at
--    INCLUDE: aktif mi, süresi dolmuş mu kontrolü tabloya dönmeden yapılır.
CREATE NONCLUSTERED INDEX IX_reservations_room_dates
    ON dbo.reservations (room_id, check_in_date, check_out_date)
    INCLUDE (status, hold_expires_at);
GO

-- 2) Misafirin rezervasyon geçmişi ("Rezervasyonlarım" ekranı): en yeni önce.
CREATE NONCLUSTERED INDEX IX_reservations_booker_created
    ON dbo.reservations (booker_guest_id, created_at DESC)
    INCLUDE (status, check_in_date, check_out_date, room_id);
GO

-- 3) Süresi dolan blokajlar (usp_expire_reservations, her dakika çalışacak job):
--    yalnızca PENDING satırlar indekste -> tablo büyüse de indeks küçük kalır.
CREATE NONCLUSTERED INDEX IX_reservations_expiry
    ON dbo.reservations (hold_expires_at)
    INCLUDE (room_id)
    WHERE status = 'PENDING';
GO

-- 4) Giriş tarihine göre: bugünkü girişler view'u (V009) ve iptal oranı kohortu.
CREATE NONCLUSTERED INDEX IX_reservations_check_in
    ON dbo.reservations (check_in_date)
    INCLUDE (room_id, status, booker_guest_id);
GO

-- 5) Misafir e-postayla arama (resepsiyon "misafir bul"). E-posta UNIQUE değildir
--    (aile üyeleri ortak e-posta kullanabilir), bu yüzden normal indeks.
CREATE NONCLUSTERED INDEX IX_guests_email
    ON dbo.guests (email);
GO

-- 6) Oda numarasıyla arama; otel filtresi room_types JOIN'iyle gelir.
--    UQ_rooms_type_number (room_type_id, room_number) numara ile tek başına aramada işe yaramaz.
CREATE NONCLUSTERED INDEX IX_rooms_number
    ON dbo.rooms (room_number)
    INCLUDE (room_type_id, status);
GO

-- 7) Gece fiyatı (fn_night_prices): oda tipinin o geceyi kapsayan sezonu.
CREATE NONCLUSTERED INDEX IX_season_prices_type_dates
    ON dbo.season_prices (room_type_id, start_date, end_date)
    INCLUDE (nightly_price, is_active);
GO

-- 8) Bakiye: bir işlemin ödemeleri (fn_stay_bill, vw_reservation_balance).
--    payments.operation_id bir yabancı anahtar; SQL Server FK'lere otomatik indeks AÇMAZ.
CREATE NONCLUSTERED INDEX IX_payments_operation_date
    ON dbo.payments (operation_id, created_at)
    INCLUDE (amount, entry_type);
GO

-- 9) Raporlar: dönemdeki ödeme hareketleri (fn_report_period "net tahsilat",
--    fn_report_room_type_collection). V009'daki tarih filtresi sargable yazıldığı için seek yapılır.
CREATE NONCLUSTERED INDEX IX_payments_created_at
    ON dbo.payments (created_at)
    INCLUDE (operation_id, amount, entry_type);
GO

-- 10) Açık konaklamalar ve dönemde çıkış yapanlar (konaklama geliri raporu).
CREATE NONCLUSTERED INDEX IX_stays_checkout
    ON dbo.stays (actual_check_out_at)
    INCLUDE (reservation_id, actual_check_in_at);
GO

-- 11) Konaklamanın hizmetleri (hesap): stay_services.stay_id FK'si için.
CREATE NONCLUSTERED INDEX IX_stay_services_stay
    ON dbo.stay_services (stay_id)
    INCLUDE (status, quantity, unit_price, extra_service_id, served_at);
GO

-- 12) Odanın son temizliği (vw_room_operational_status: MAX(completed_at)).
CREATE NONCLUSTERED INDEX IX_cleaning_room_completed
    ON dbo.cleaning_tasks (room_id, completed_at DESC)
    INCLUDE (status);
GO

-- 13) E-posta kuyruğu: "gönderilecek sıradaki işler" (status = PENDING, zamanı gelmiş).
CREATE NONCLUSTERED INDEX IX_outbox_pending
    ON dbo.email_outbox (status, next_attempt_at);
GO

-- 14) İşlem geçmişi ekranı: bir kaydın (rezervasyon/ödeme) audit satırları, en yeni önce.
CREATE NONCLUSTERED INDEX IX_audit_logs_record
    ON dbo.audit_logs (table_name, record_id, occurred_at DESC)
    INCLUDE (action, actor_user_id, source);
GO
