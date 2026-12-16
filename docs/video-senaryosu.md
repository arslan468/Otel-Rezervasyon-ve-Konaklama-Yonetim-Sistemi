# Tanıtım videosu senaryosu

Ödev, YouTube'a yüklenecek kısa bir tanıtım videosu istiyor. Videoda şunlar mutlaka görünmeli:
**çakışan rezervasyon denemesi**, **başarısız check-out'ta ROLLBACK** ve **trigger'ların çalışması**.

Hedef süre: **8–10 dakika**. İki kişi sırayla anlatır (A = Alp, E = Efe).

## Çekimden önce

- [ ] `docs/deploy.md` > "Canlıda uçtan uca kontrol" yapıldı, hepsi yeşil.
- [ ] `python3 scripts/migrate.py backup` ile yedek alındı.
- [ ] Postman'da "Anadolu Hotels - yerel" ortamı seçili, `baseUrl` canlı adres, `demoPassword` girilmiş.
- [ ] Tarayıcıda üç ayrı pencere: misafir, resepsiyon (İstanbul), yönetici. Yakınlaştırma %110–125 (yazılar okunur olsun).
- [ ] SQL için Azure Data Studio veya VS Code mssql eklentisi `AnadoluHotels`'e bağlı. Aşağıdaki sorgular hazır sekmelerde.
- [ ] Bildirimler kapalı, masaüstü temiz. Ekran kaydı: macOS'ta Cmd+Shift+5 veya OBS, 1080p.
- [ ] Ses: sessiz oda, mikrofonlu kulaklık.

## Sahneler

| # | Süre | Kim | Ekranda | Söylenecek |
| --- | --- | --- | --- | --- |
| 1 | 0:00–0:40 | A | README'nin üstü, ER görseli | "Anadolu Hotels: dört otelli zincir için rezervasyon ve konaklama sistemi. SQL Server 2022, Spring Boot, React. Kritik kurallar veritabanında." |
| 2 | 0:40–1:30 | A | ER diyagramı yakın; `room_night_locks` ve `reservation_nights` | "24 tablo, 3NF. Ödevin 13 tablosu ve ihtiyaçtan doğan ek tablolar. Gece fiyatı işlem anındaki anlaşma olduğu için saklanıyor; bu tekrar değil." |
| 3 | 1:30–2:30 | E | Misafir: arama -> rezervasyon -> 30 dk sayaç -> bölünmüş ödeme -> CONFIRMED | "Boş oda araması `usp_find_available_rooms`. Rezervasyon 30 dakikalık blokaj, ödeme tek transaction." |
| 4 | 2:30–3:40 | E | Postman 03: "Odalar dolana kadar blokaj -> 409" (Runner), sonra SQL sorgusu A | **Çakışma.** "İstanbul'un 4 Suit odası aynı geceye dolunca beşinci istek 409 alıyor. Engeli trigger ve `room_night_locks`'un (oda, gece) birincil anahtarı sağlıyor; uygulama kodu değil." |
| 5 | 3:40–4:30 | E | SQL sorgusu B (doğrudan INSERT denemesi) | **Trigger (çakışma) kanıtı.** "Backend'i atlayıp tabloya doğrudan çakışan rezervasyon yazıyorum: `tr_reservations_inventory` reddediyor." |
| 6 | 4:30–5:30 | A | Resepsiyon: Bugün -> check-in -> oda panosunda OCCUPIED -> ek hizmet | **Trigger (oda durumu).** "Check-in'de oda durumunu `tr_stays_room_status` trigger'ı OCCUPIED yaptı; kod oda tablosuna hiç yazmıyor." |
| 7 | 5:30–6:50 | A | Postman 04: yanlış tutarla check-out (400) -> Kanıt 1–4; ardından SQL sorgusu C | **ROLLBACK.** "Tahsilat bakiyeye eşit değil, procedure 51004 attı ve transaction geri alındı: konaklama açık, rezervasyon CHECKED_IN, hesap aynı, oda hâlâ OCCUPIED." |
| 8 | 6:50–7:30 | A | Resepsiyon ekranında doğru tutarla check-out -> oda CLEANING -> temizlik bitir -> AVAILABLE | **Trigger (temizlik).** "Doğru tutarla aynı işlem tamamlanıyor; oda önce CLEANING, temizlik bitince AVAILABLE." |
| 9 | 7:30–8:20 | E | Yönetici: İşlem geçmişi, az önceki rezervasyon ve ödeme; SQL sorgusu D | **Trigger (log).** "Rezervasyon ve ödeme değişikliklerini `tr_reservations_audit` ve `tr_payments_audit` önce/sonra JSON olarak yazdı." |
| 10 | 8:20–9:00 | E | Postman 02: rolü ADMIN yapılmış token -> 401; misafir -> admin 403 | "JWT imzalı; token'daki rolü değiştirmek imzayı bozuyor, sunucu tanımıyor." |
| 11 | 9:00–9:40 | A | Yönetici raporları ve grafikler; `docs/index-benchmark.md` tablosu | "Aylık doluluk ve tahsilat `usp_report_monthly`'den. İndeksle müsaitlik sorgusu 521 sayfadan 3 sayfaya indi." |
| 12 | 9:40–10:00 | A+E | GitHub: PR listesi, yeşil CI | "Her gün iki commit, her PR'da beş otomatik kontrol. Teşekkürler." |

## SQL sorguları (hazır sekmeler)

```sql
-- A) Sahne 4: Suit'in o gecesi için kilitler (Postman'ın seçtiği tarihi yazın)
SELECT l.room_id, rm.room_number, l.night_date, r.reservation_code, r.status
FROM dbo.room_night_locks AS l
JOIN dbo.rooms AS rm ON rm.id = l.room_id
JOIN dbo.reservations AS r ON r.id = l.reservation_id
WHERE l.night_date = '2027-05-10'            -- <- Postman'daki checkIn
ORDER BY rm.room_number;

-- B) Sahne 5: backend'i atlayıp, A'daki bir rezervasyonun AYNI odası ve AYNI tarihleri için
--    tabloya doğrudan yeni rezervasyon yazmayı dene. tr_reservations_inventory trigger'ı oda-gece
--    kilidini yazmaya çalışır, (room_id, night_date) zaten dolu olduğu için hata verir ve INSERT
--    geri alınır. Yani kural uygulama kodunda değil, veritabanında.
BEGIN TRAN;
INSERT INTO dbo.reservations (reservation_code, booker_guest_id, room_id, check_in_date, check_out_date,
                              party_size, hold_expires_at, created_by_user_id)
SELECT 'AH991231-99999', booker_guest_id, room_id, check_in_date, check_out_date,
       1, DATEADD(minute, 30, SYSUTCDATETIME()), created_by_user_id
FROM dbo.reservations
WHERE reservation_code = 'AH......-.....';    -- <- A'daki bir rezervasyon kodu
ROLLBACK;

-- C) Sahne 7: ROLLBACK sonrası durum (stayId Postman'dan)
SELECT s.id, s.actual_check_out_at, r.status AS rezervasyon, rm.status AS oda
FROM dbo.stays AS s
JOIN dbo.reservations AS r ON r.id = s.reservation_id
JOIN dbo.rooms AS rm ON rm.id = r.room_id
WHERE s.id = 393;                             -- <- Postman'daki stayId

-- D) Sahne 9: son işlem kayıtları
SELECT TOP (10) table_name, record_id, action, occurred_at, new_values
FROM dbo.audit_logs
ORDER BY occurred_at DESC;
```

B sorgusu `BEGIN TRAN ... ROLLBACK` içinde olduğu için başarılı olsa bile veriyi değiştirmez;
beklenen sonuç INSERT satırında **Msg 51001** (trigger'ın çakışma hatası) almaktır; aynısı
`database/tests/04_reservation_overlap.sql`'de her PR'da test ediliyor. Çekimden önce bir kez deneyin.

## Çekimden sonra

- [ ] Videoyu izleyip üç zorunlu anın (sahne 4–5, 7, 6/8/9) net göründüğünü kontrol edin.
- [ ] YouTube'a **Liste dışı** (unlisted) yükleyin. Başlık: "Anadolu Hotels: Otel Rezervasyon ve Konaklama Yönetim Sistemi (VTYS 2026-2027)".
- [ ] Açıklamaya depo linkini ve zaman damgalarını (sahne başlangıçları) ekleyin.
- [ ] Linki README'ye ekleyin (18. gün).
- [ ] Videoda şifre, `.env` içeriği veya JWT anahtarı görünmediğini kontrol edin. Token görünürse sorun değil, 60 dakikada geçersiz olur.
