# Teslim kontrol listesi

Bu belge ödev PDF'indeki ("Veritabanı Yönetim Sistemleri Dersi Projesi, Otel Rezervasyon ve
Konaklama Yönetim Sistemi") her maddeyi tek tek ele alır: maddenin depoda **nerede** karşılandığı
ve **nasıl kanıtlandığı**. Teslimden önce ve sunumdan önce bu liste baştan sona okunur.

- Kontrol tarihi: 17 Aralık 2026 (Gün 18). Teslim: 25 Aralık 2026.
- İşaretler: ✅ tamam, ⏳ bekliyor (bizim dışımızda bir adım gerekiyor).
- "CI" sütunundaki adlar `.github/workflows/ci.yml` içindeki işlerdir; her PR'da otomatik koşar.
  Yani buradaki kanıtların çoğu her değişiklikte yeniden doğrulanır, bir kez yapılıp unutulmaz.

## 1. Genel

| Madde | Durum | Nerede / kanıt |
| --- | --- | --- |
| İki kişilik grup, kendi GitHub deposu | ✅ | Bu depo; commit geçmişinde iki üye, her gün iki commit (`docs/handover.md`) |
| Teknoloji: Spring Boot + MSSQL | ✅ | `backend/` (Java 21, Spring Boot 4.1), SQL Server 2022 |
| Tüm bileşenlerden grup sorumlu | ✅ | `docs/roadmap-18-gun.md` görev dağılımı |

## 2. Veritabanı tabloları (PDF'teki 13 tablo)

PDF'teki Türkçe tablo adlarının veritabanındaki karşılığı. Ayrıntılı sütun listesi:
`docs/project-contract.md` veri sözlüğü, şema: `V001__catalog.sql`, `V002__transactions.sql`.

| PDF tablosu | Durum | Tablo | Not |
| --- | --- | --- | --- |
| OdaTipi | ✅ | `room_types` | tip kodu STANDARD/DELUXE/SUITE (CHECK), kapasite, açıklama, `base_price` |
| Oda | ✅ | `rooms` | numara, kat, tip, `status` AVAILABLE/OCCUPIED/CLEANING/MAINTENANCE |
| SezonFiyati | ✅ | `season_prices` | `[start_date, end_date)`, gecelik fiyat |
| Misafir | ✅ | `guests` | ad, soyad, TC/pasaport, telefon, e-posta, doğum tarihi |
| Kullanici | ✅ | `users` | e-posta, BCrypt özeti, rol, `guest_id` veya `staff_id` |
| Personel | ✅ | `staff` | ad, soyad, görev RECEPTION/HOUSEKEEPING/MANAGER, işe giriş |
| Rezervasyon | ✅ | `reservations` (+ `reservation_nights`) | durum PENDING/CONFIRMED/CANCELLED/COMPLETED (+ EXPIRED, CHECKED_IN, NO_SHOW) |
| Konaklama | ✅ | `stays` | gerçek giriş/çıkış zamanı, işlemi yapan personel |
| EkHizmet | ✅ | `extra_services` | ad, birim fiyat (otel bazında) |
| KonaklamaHizmeti | ✅ | `stay_services` | konaklama, hizmet, adet, tarih, o anki birim fiyat |
| Odeme | ✅ | `payments` (+ `payment_methods`) | tutar, tür (nakit, kart, ...), tarih |
| TemizlikKaydi | ✅ | `cleaning_tasks` | oda, personel, tarih, durum |
| IslemLog | ✅ | `audit_logs` | yalnız trigger'lar yazar |
| Ek tablolar | ✅ | toplam 24 tablo | `hotels` (çoklu otel), `room_night_locks` (çakışma kilidi), `calendar_dates`, `email_outbox` vb. |
| Normalizasyon 3NF + ER diyagramı | ✅ | [ER](images/er-diagram.png), `final-rapor.md` bölüm 3 | SQL `tests/01`, `tests/02` şemayı doğrular |

## 3. Zorunlu veritabanı nesneleri

| Madde | Durum | Nesne | Kanıt |
| --- | --- | --- | --- |
| TRIGGER 1: çakışan rezervasyonu engelle | ✅ | `tr_reservations_inventory` + `room_night_locks` birincil anahtarı (oda, gece) | SQL `tests/04`; Postman 03 (409 ROOM_UNAVAILABLE); video sahnesi |
| TRIGGER 2: check-in -> dolu, check-out -> temizlikte | ✅ | `tr_stays_room_status` (temizlik bitince boş: `tr_cleaning_tasks_room_status`) | SQL `tests/09`, `tests/10`; Postman 04 kanıt 4 |
| TRIGGER 3: rezervasyon ve ödeme değişikliğini IslemLog'a yaz | ✅ | `tr_reservations_audit`, `tr_payments_audit` -> `audit_logs` | SQL `tests/05`; yönetici "İşlem geçmişi" ekranı |
| Ek trigger'lar | ✅ | `tr_payments_validate`, `tr_rooms_validate`, `tr_season_prices_validate` (toplam 8) | SQL `tests/05` |
| PROCEDURE 1: tarih + oda tipi için boş odalar | ✅ | `usp_find_available_rooms` | SQL `tests/06`; `GET /api/v1/availability` |
| PROCEDURE 2: konaklama toplamı (sezon + hizmet) | ✅ | `usp_calculate_stay_total` (hesap `fn_stay_bill`, gece fiyatı `fn_night_prices`) | SQL `tests/10`; `GET /reception/stays/{id}/bill` |
| PROCEDURE 3: aylık doluluk ve gelir raporu | ✅ | `usp_report_monthly`, `usp_report_period` | SQL `tests/11`; yönetici "Raporlar" |
| Ek procedure'ler | ✅ | toplam 13 (hold, ödeme, iptal, süre dolumu, check-in, hizmet, check-out, no-show ...) | SQL `tests/07`, `tests/09` |
| VIEW 1: bugün giriş/çıkış yapacaklar | ✅ | `vw_today_arrivals_departures` | SQL `tests/11`; resepsiyon "Bugün" |
| VIEW 2: oda bazında durum + son temizlik | ✅ | `vw_room_operational_status` | SQL `tests/11`; resepsiyon "Oda panosu" |
| Ek view'lar | ✅ | `vw_reservation_balance`, `vw_cleaning_durations` (toplam 4) | |
| TRANSACTION: check-out tek transaction, hata -> ROLLBACK | ✅ | `usp_check_out` (`SET XACT_ABORT ON`, `BEGIN TRAN`, `TRY/CATCH`) | SQL `tests/10` önce/sonra karşılaştırması; Postman 04 (dört kanıt isteği) |
| İndeks: rezervasyon tarihleri, oda no, misafir e-postası | ✅ | `V010__indexes.sql` (14 indeks) + UNIQUE kısıtları | SQL `tests/12` |
| İndeksli/indekssiz süre farkı raporda | ✅ | [index-benchmark.md](index-benchmark.md): 521 -> 3 mantıksal okuma | CI `database` işi `migrate.py benchmark` adımı |
| Örnek veri: ≥20 oda, ≥50 misafir, ≥200 rezervasyon | ✅ | 4 otel, 80 oda, 200 misafir, 800 rezervasyon (`seed/002_demo_data.sql`) | SQL `tests/08` |
| Tarih aralığı kontrolü | ✅ | gece bazlı kilit + CHECK kısıtları (`check_in < check_out`) | SQL `tests/04`, `tests/06` |

## 4. Backend

| Madde | Durum | Nerede | Kanıt |
| --- | --- | --- | --- |
| REST uç noktaları **GET/POST/PUT/DELETE** | ✅ | `backend/.../controller/*`. DELETE: `/admin/room-types/{id}`, `/admin/rooms/{id}`, `/admin/season-prices/{id}`, `/admin/extra-services/{id}`, `/admin/staff/{id}` (Gün 18) | `AdminCatalogControllerTest`, `AdminStaffControllerTest`; Postman 05 |
| Katmanlı mimari: Entity, Repository, Service, Controller | ✅ | `entity/` (14 JPA entity, Gün 18), `repository/`, `service/`, `controller/`, `dto/` | `EntityMappingTest`; açılışta `ddl-auto: validate` (CI `api` işi gerçek veritabanında); `final-rapor.md` bölüm 2 |
| JWT + rol bazlı yetki (misafir, resepsiyon, yönetici) | ✅ | `security/` (HS256, 60 dk), `SecurityConfig` | `SecurityRulesTest`, `JwtTokenServiceTest`; Postman 02 (401, 403, JWT kurcalama) |
| Procedure ve view'lar API'den çağrılıyor | ✅ | `ProcedureExecutor` (13 procedure), repository sorgularında view'lar | backend testleri; CI `api` işi gerçek veritabanında |
| E-posta bildirimi (ek puan) | ✅ | `email_outbox` + `EmailOutboxJob` (Gmail SMTP) | SQL `tests/13`, `EmailOutboxJobTest`. Canlıda `.env`'e uygulama şifresi gerekir |

**Gün 18'de kapatılan eksik.** PDF yönetici için "ekleyebilecek, güncelleyebilecek, **silebilecek**" ve
REST için "GET/POST/PUT/**DELETE**" diyor. Önceden yalnız pasifleştirme vardı. Artık oda tipi, oda,
sezon fiyatı, ek hizmet ve personel için gerçek `DELETE` var. Kural şu: hiç kullanılmamış kayıt
(ör. yanlış girilmiş) fiziksel olarak silinir ve 204 döner. Rezervasyon, konaklama veya hesapla ilişkili
kayıtları yabancı anahtarlar (`NO ACTION`) korur. SQL Server 547 hatası verir, API bunu 409 IN_USE'a
çevirir ve kullanıcıya pasifleştirmeyi önerir. Geçmiş kayıtlar ve raporlar bu yüzden hiçbir zaman bozulmaz.
Oteller silinmez, çünkü tüm kataloğun köküdür. Bu karar `docs/decisions.md` dosyasında 17 Aralık tarihiyle yazılı.

**Gün 18'de kapatılan ikinci eksik.** PDF katmanlı mimaride **Entity** katmanını sayıyor. Backend
tabloları yalnız JdbcTemplate ve procedure'lerle kullanıyordu, `entity/` paketi yoktu. Artık PDF'teki 13
tablo ve otel tablosu JPA entity olarak modelli; yabancı anahtarlar `@ManyToOne` ilişkileri. Uygulama
açılırken Hibernate her entity'yi gerçek şemayla karşılaştırır (`ddl-auto: validate`); uymazsa uygulama
açılmaz. Entity'ler `@Immutable`: yazmalar yine kuralları uygulayan procedure'lerden geçer.

## 5. Frontend

| Ekran (PDF) | Durum | Sayfa |
| --- | --- | --- |
| Misafir: kayıt / giriş | ✅ | `pages/public/RegisterPage.tsx`, `LoginPage.tsx` |
| Misafir: tarih + oda tipine göre boş oda arama | ✅ | `pages/public/AvailabilityPage.tsx` |
| Misafir: rezervasyon yapma ve iptal | ✅ | `AvailabilityPage` -> `pages/guest/ReservationDetailPage.tsx` (`PaymentPanel`, `CancelPanel`) |
| Misafir: geçmiş konaklamalar | ✅ | `pages/guest/MyReservationsPage.tsx` ("Geçmiş" sekmesi) |
| Resepsiyon: günlük giriş/çıkış listesi | ✅ | `pages/reception/TodayPage.tsx` |
| Resepsiyon: check-in / check-out | ✅ | `ReceptionReservationPage.tsx`, `StayPanel.tsx` |
| Resepsiyon: ek hizmet ekleme, ödeme alma | ✅ | `StayPanel.tsx` (hizmet, hesap, check-out tahsilatı) |
| Yönetici: oda, oda tipi, sezon fiyatı, ek hizmet CRUD | ✅ | `pages/admin/CatalogPage.tsx`; "Sil" düğmesi iki adımlı onaylı (`components/DeleteButton.tsx`) |
| Yönetici: personel CRUD | ✅ | `pages/admin/StaffPage.tsx` (ekle, düzenle, sil, hesap aç) |
| Yönetici: aylık doluluk ve gelir raporu | ✅ | `pages/admin/ReportsPage.tsx` |
| Grafikli rapor (ek puan) | ✅ | `MonthlyCharts.tsx` (Recharts, iki ayrı grafik + tablo görünümü) |
| Ek: oda panosu, temizlik, işlem geçmişi | ✅ | `RoomsPage.tsx`, `CleaningPage.tsx`, `AuditLogPage.tsx` |

## 6. Test ve sunum

| Madde | Durum | Nerede / kanıt |
| --- | --- | --- |
| Postman veya Swagger ile test, koleksiyon teslim | ✅ | `postman/` (5 klasör, 39 istek), Swagger `/swagger-ui.html`; CI `api` işi her PR'da newman ile koşar |
| Videoda çakışan rezervasyon denemesi | ✅ hazır | `video-senaryosu.md` sahne 5 ve SQL sorgusu B |
| Videoda başarısız check-out ROLLBACK | ✅ hazır | `video-senaryosu.md` sahne 8 |
| Videoda tetikleyicilerin çalışması | ✅ hazır | `video-senaryosu.md` sahneler 6–9 (oda durumu, işlem geçmişi) |
| Tanıtım videosu YouTube'a yüklendi | ⏳ | Çekim ve yükleme ekipte. Link README'deki "Video ve canlı site" bölümüne yazılacak |

## 7. Proje çıktısı (teslim edilecekler)

| Çıktı | Durum | Nerede |
| --- | --- | --- |
| Tüm API'leri çalışan backend | ✅ | `backend/`; `docs/setup.md` ile yerelde, `docs/deploy.md` ile canlıda |
| Tablo, trigger, procedure, view ve örnek veri içeren SQL betiği | ✅ | `database/anadolu_hotels_tam_kurulum.sql` (CI boş veritabanına kurup doğruluyor) |
| Temel arayüzlü çalışan frontend | ✅ | `frontend/` |
| Rapor: ER, test senaryoları, Postman/Swagger, indeks karşılaştırması | ✅ | `docs/final-rapor.md`, `docs/test-report.md`, `docs/index-benchmark.md` |
| Canlı site (bizim ek hedefimiz, PDF zorunlu tutmuyor) | ⏳ | `docs/deploy.md` adımları; alan adı, Cloudflare ve Mac kurulumu ekipte |

## 8. Değerlendirme tablosuna göre özet

| Bileşen (puan) | Kanıtın ana yeri |
| --- | --- |
| Veritabanı tasarımı, ER, normalizasyon, örnek veri (30) | Bölüm 2, `final-rapor.md` 3–4 |
| TRIGGER, PROCEDURE, VIEW, TRANSACTION, indeks (25) | Bölüm 3, SQL testleri `04–12` |
| Backend API, katmanlı mimari, JWT, yetki (20) | Bölüm 4, Postman 02–05 |
| Frontend ekranları (10) | Bölüm 5 |
| Test, video, rapor, GitHub düzeni (15) | Bölüm 6–7, PR geçmişi (her gün bir PR, yeşil CI) |
| Ek puan: e-posta, çoklu otel, grafikli rapor (+10) | `EmailOutboxJob`; 4 otel + `fn_actor_can_act`; `MonthlyCharts.tsx` |

## 9. Teslimden önce elle yapılacaklar

1. Videoyu `docs/video-senaryosu.md` sırasıyla çek, YouTube'a yükle (liste dışı olabilir), linki README'ye yaz.
2. Canlıya alma isteniyorsa `docs/deploy.md`: Mac'te `.env` (JWT_SECRET_BASE64, DEMO_PASSWORD,
   DB_PASSWORD, MSSQL_SA_PASSWORD, isteğe bağlı MAIL_*), Docker, Cloudflare Tunnel ve Pages. Linki README'ye yaz.
3. Sunum öncesi `python3 scripts/migrate.py backup` ile yedek al.
4. Son PR yeşil ve birleşmiş olsun; ardından `v1.0` sürüm etiketi.
5. Sözlü sınav hazırlığı: `docs/savunma-notlari.md` ve `docs/handover.md` "Nasıl anlatırım" notları.
