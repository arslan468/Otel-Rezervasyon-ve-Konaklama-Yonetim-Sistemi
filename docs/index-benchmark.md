# İndeks karşılaştırması (önce / sonra)

Bu belge hocanın "indeks karşılaştırması" şartının kanıtıdır. Sayılar elle yazılmadı: hepsi CI'daki "İndeks karşılaştırması (benchmark)" adımının günlüğündeki `BENCHMARK ...` satırlarından alındı. Aynı betik her PR'da yeniden çalışır.

## Nasıl ölçüldü?

| Konu | Değer |
| --- | --- |
| Betik | `database/benchmark/index_comparison.sql` (`python3 scripts/migrate.py benchmark`) |
| Veritabanı | Ayrı `AnadoluHotelsBenchmark`; asıl veritabanının doğruluk indekslerine dokunulmaz |
| Tablo | `bench_reservations`: `dbo.reservations` ile aynı sütun tipleri, clustered PK `id` |
| Veri | 60.000 satır, sabit formül (200 oda x 300 rezervasyon, 5.000 misafir); her çalıştırmada aynı |
| Tekrar | 1 ısınma + 5 ölçüm; **medyan** raporlanır |
| Ölçü | Mantıksal okuma (8 KB sayfa), CPU ms, geçen süre µs (`sys.dm_exec_requests` farkı); ayrıca `SET STATISTICS IO ON` mesajları |
| Sunucu | GitHub Actions `ubuntu-latest`, SQL Server 2022 konteyneri |

**Sorgular (parametreler sabit):**

- **Q1 müsaitlik:** `room_id = 117`, `[2027-06-01, 2027-06-05)` ile kesişen aktif rezervasyon sayısı. İndeks: `IX_reservations_room_dates (room_id, check_in_date, check_out_date) INCLUDE (status, hold_expires_at)`.
- **Q2 misafir geçmişi:** `booker_guest_id = 2345` için en yeni 20 rezervasyon (`ORDER BY created_at DESC`). İndeks: `IX_reservations_booker_created (booker_guest_id, created_at DESC) INCLUDE (...)`.

## Sonuçlar

Kaynak: PR 16'nın CI çalıştırması (11 Aralık 2026). Tablo 60.000 satır, clustered indeks 521 sayfa.

**Tablonun kendi okuması (`SET STATISTICS IO ON`, tek çalıştırma):**

| Sorgu | İndekssiz | İndeksli | Plan |
| --- | --- | --- | --- |
| Q1 müsaitlik | 521 sayfa | 3 sayfa | Clustered Index Scan → Index Seek |
| Q2 misafir geçmişi | 521 sayfa | 2 sayfa | Clustered Index Scan + Sort → Index Seek (sıralı, Sort yok) |

**Ölçüm döngüsünün medyanları (5 ölçüm, `sys.dm_exec_requests` farkı):**

| Sorgu | Aşama | Mantıksal okuma | CPU ms | Süre µs |
| --- | --- | --- | --- | --- |
| Q1 müsaitlik | indekssiz | 521 | 2 | 4059 |
| Q1 müsaitlik | indeksli | 3 | 0 | 0 |
| Q2 misafir geçmişi | indekssiz | 544 | 2 | 0 |
| Q2 misafir geçmişi | indeksli | 24 | 0 | 0 |

Okumalar:

- Q1'de okunan sayfa sayısı 521'den 3'e indi. İndekssizde tablonun bütün sayfaları okunuyor, indeksli sorgu ise B-ağacında yalnızca kök, ara düzey ve yaprak sayfasını okuyor.
- Q2'de ölçüm döngüsü 544 → 24 gösteriyor. Bu sayılara bulunan 20 satırın tablo değişkenine (`@top`) yazılmasının yaklaşık 22 okuması da dahil. Tablonun kendi okuması STATISTICS IO satırındaki 521 → 2'dir.
- Süre ve CPU bu boyutta milisaniyenin altında kalıyor. Sunucu saatinin çözünürlüğü yüzünden bazı ölçümler 0 µs çıktı; bu yüzden süreden yüzde hesaplanmadı, karşılaştırma okuma sayısına dayanıyor.

## Nasıl yorumlanır? (sunumda anlatılacak)

- **İndekssiz:** Tek indeks clustered PK (`id`) olduğu için SQL Server aranan odayı veya misafiri bulmak için tablonun bütün sayfalarını okur (Clustered Index **Scan**). Okuma sayısı tablo büyüdükçe doğrusal artar.
- **İndeksli:** B-ağacında birkaç sayfa inerek doğrudan ilgili satırlara gider (Index **Seek**). Sorgunun istediği bütün sütunlar indekste (anahtar + INCLUDE) olduğu için tabloya geri dönülmez (key lookup yok). Okuma sayısı tablo büyüklüğünden neredeyse bağımsızdır.
- **Neden asıl ölçü mantıksal okuma?** Süre makinenin o anki yüküne göre oynar; aynı veri ve aynı plan için okunan sayfa sayısı ise sabittir. Bu yüzden süre bilgi amaçlı verilir, karşılaştırma okumaya dayanır. 800 satırlık demo verisinde fark görünmez, bu yüzden 60.000 satır kullanıldı.
- **Bedeli:** Her indeks INSERT/UPDATE/DELETE'te ayrıca güncellenir ve disk kaplar. V010'da yalnızca gerçekten kullanılan sorgulara indeks eklendi; ilk anahtar sütunu her zaman eşitlik aranan sütundur (`room_id`, `booker_guest_id`).
- **Sargable yazım:** Rapor sorgularında (V009) tarih filtresi `created_at >= DATEADD(hour, -3, @from)` biçiminde yazıldı. Sütun fonksiyona sokulsaydı (`CAST(DATEADD(hour, 3, created_at) AS date) >= @from`) `IX_payments_created_at` seek yapamaz, tüm indeksi tarardı.

## Bütün indeksler (V010)

| İndeks | Anahtar / INCLUDE | Kullanan |
| --- | --- | --- |
| IX_reservations_room_dates | (room_id, check_in_date, check_out_date) INCLUDE (status, hold_expires_at) | müsaitlik, çakışma |
| IX_reservations_booker_created | (booker_guest_id, created_at DESC) | Rezervasyonlarım |
| IX_reservations_expiry | (hold_expires_at) INCLUDE (room_id) WHERE status = 'PENDING' | süresi dolan blokaj job'u |
| IX_reservations_check_in | (check_in_date) | bugünkü girişler, iptal oranı |
| IX_guests_email | (email) | misafir arama |
| IX_rooms_number | (room_number) INCLUDE (room_type_id, status) | oda arama |
| IX_season_prices_type_dates | (room_type_id, start_date, end_date) | gece fiyatı |
| IX_payments_operation_date | (operation_id, created_at) | bakiye |
| IX_payments_created_at | (created_at) | net tahsilat raporu |
| IX_stays_checkout | (actual_check_out_at) | konaklama geliri, açık konaklamalar |
| IX_stay_services_stay | (stay_id) | hesap |
| IX_cleaning_room_completed | (room_id, completed_at DESC) | son temizlik |
| IX_outbox_pending | (status, next_attempt_at) | e-posta kuyruğu |
| IX_audit_logs_record | (table_name, record_id, occurred_at DESC) | işlem geçmişi |

`database/tests/12_indexes.sql` bu indekslerin varlığını ve anahtar sırasını her PR'da kontrol eder.
