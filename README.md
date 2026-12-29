# Anadolu Hotels: Otel Rezervasyon ve Konaklama Yönetim Sistemi

Veritabanı Yönetim Sistemleri dersi (2026–2027) dönem projesi. Dört şehirde (İstanbul, Ankara,
Sivas, Çankırı) oteli olan bir zincirin oda, rezervasyon, konaklama, ödeme, ek hizmet, temizlik
ve personel süreçlerini yönetir. Kritik iş kuralları **veritabanı seviyesinde** (kısıt, trigger,
stored procedure, view, transaction) uygulanır; uygulama kodu bunları yalnızca çağırır.

**Geliştiriciler:** [Mehmet Alp ARSLAN](https://github.com/arslan468) · [Efe Burak TİRYAKİ](https://github.com/EfeBurak-Tiryaki)
**Teslim:** 25 Aralık 2026

![ER diyagramı](docs/images/er-diagram.png)

## Video ve canlı site

| | Bağlantı | Not |
| --- | --- | --- |
| Tanıtım videosu (YouTube) | https://youtu.be/HNh0-ULfQwg | Senaryo: [docs/video-senaryosu.md](docs/video-senaryosu.md). Çakışan rezervasyon, check-out ROLLBACK ve trigger'lar gösterilir |
| Canlı site | https://otel.mehmetalparslan.com.tr | Kurulum: [docs/deploy.md](docs/deploy.md). Frontend Cloudflare Pages, API Worker + Cloudflare Tunnel |
| Canlı API belgeleri (Swagger) | https://otel-api.kazem-yapi.workers.dev/swagger-ui.html | API kökü: https://otel-api.kazem-yapi.workers.dev |
| Sürüm | `v1.0` (teslim sürümü) | Değişiklik özeti: [docs/surum-notlari.md](docs/surum-notlari.md) |

<!-- Linkler gerçek adresler belli olunca buraya yazılır; tahmini veya örnek adres yazılmaz.
     Demo hesapların parolası README'ye yazılmaz: sunumda/teslim notunda ayrıca verilir. -->

## Teknolojiler

| Katman | Teknoloji |
| --- | --- |
| Veritabanı | Microsoft SQL Server 2022 (T-SQL) |
| Backend | Java 21, Spring Boot 4.1, Spring Security (JWT, HS256), JdbcTemplate + JPA |
| Frontend | React 19, TypeScript 7 (strict), Vite 8, React Router 8, Recharts |
| Test | JUnit 5 + Mockito, SQL test betikleri, Postman/newman, GitHub Actions |
| Canlı ortam | Docker Compose + Cloudflare Tunnel (backend, SQL Server), Workers VPC köprüsü (API), Cloudflare Pages (frontend) |

## Ödev gereksinimleri ve karşılıkları

| Gereksinim | Karşılığı | Kanıt |
| --- | --- | --- |
| 13 zorunlu tablo, 3NF, ER | 24 tablo (`V001`, `V002`), [ER diyagramı](docs/images/er-diagram.png) | `database/tests/01–02` |
| Çakışan rezervasyonu engelleyen trigger | `tr_reservations_inventory` + `room_night_locks` PK (oda, gece) | `tests/04`, Postman 03 (409) |
| Check-in -> dolu, check-out -> temizlikte trigger'ı | `tr_stays_room_status`, `tr_cleaning_tasks_room_status` | `tests/09`, `10` |
| Rezervasyon ve ödeme değişikliklerini loglayan trigger | `tr_reservations_audit`, `tr_payments_audit` -> `audit_logs` | `tests/05`, yönetici "İşlem geçmişi" ekranı |
| Boş oda listeleyen procedure | `usp_find_available_rooms` | `tests/06`, `GET /availability` |
| Konaklama toplamını hesaplayan procedure | `usp_calculate_stay_total` (+ `fn_stay_bill`) | `tests/10`, `GET /reception/stays/{id}/bill` |
| Aylık doluluk ve gelir raporu procedure'ü | `usp_report_monthly`, `usp_report_period` | `tests/11`, yönetici raporları |
| Bugünkü giriş/çıkış view'ı | `vw_today_arrivals_departures` | `tests/11`, resepsiyon "Bugün" ekranı |
| Oda durumu ve son temizlik view'ı | `vw_room_operational_status` | `tests/11`, resepsiyon oda panosu |
| Check-out transaction + ROLLBACK | `usp_check_out` (XACT_ABORT + TRY/CATCH) | `tests/10` önce/sonra kanıtı, Postman 04 |
| İndeks + indeksli/indekssiz fark | `V010` (14 indeks) | [docs/index-benchmark.md](docs/index-benchmark.md): 521 -> 3 sayfa okuma |
| Örnek veri (≥20 oda, ≥50 misafir, ≥200 rezervasyon) | 80 oda, 200 misafir, 800 rezervasyon | `tests/08` |
| REST API (GET/POST/PUT/DELETE), katmanlı mimari | `controller` -> `service` -> `repository` -> procedure; tablolar `entity/` (JPA, açılışta şema doğrulaması) | Swagger: `/swagger-ui.html`, `EntityMappingTest` |
| JWT + 3 rol | GUEST, RECEPTION, ADMIN | `SecurityRulesTest`, Postman 02 |
| Procedure/view'ların API'den çağrılması | 13 procedure'ün hepsi `ProcedureExecutor` ile (biri dakikalık işten), 3 view repository sorgularından | backend testleri, Postman |
| Misafir, resepsiyon, yönetici ekranları | `frontend/src/pages/{public,guest,reception,admin}`; yönetici ekle/düzenle/sil | |
| Yönetici silme | `DELETE` oda tipi, oda, sezon, hizmet, personel; kullanılmışsa 409 IN_USE | Postman 05 |
| Postman/Swagger koleksiyonu | [postman/](postman/) (41 istek) | CI `api` işi |
| Rapor, video | [docs/final-rapor.md](docs/final-rapor.md), [docs/video-senaryosu.md](docs/video-senaryosu.md) | |
| **Ek puan:** e-posta bildirimi | Outbox + `EmailOutboxJob` | `tests/13`, `EmailOutboxJobTest` |
| **Ek puan:** çoklu otel | 4 otel; resepsiyonist yalnız kendi otelini görür | `fn_actor_can_act` |
| **Ek puan:** grafikli rapor | Aylık doluluk ve tahsilat grafikleri | yönetici "Raporlar" |

Tek dosyalık SQL teslim betiği: [database/anadolu_hotels_tam_kurulum.sql](database/anadolu_hotels_tam_kurulum.sql)
(tablolar, trigger'lar, procedure'ler, view'lar, fonksiyonlar, indeksler ve örnek veri).

## Depo yapısı

```
.
├── backend/     Spring Boot: controller / service / repository / security / job / mail
├── database/    bootstrap, migrations (V001–V010), seed, tests (14), benchmark, tek dosyalık betik
├── frontend/    React uygulaması (genel, misafir, resepsiyon, yönetici sayfaları)
├── postman/     Postman koleksiyonu, ortam dosyası ve onu üreten betik
├── scripts/     migrate.py: kurulum, test, yedek, uygulama kullanıcısı
├── docs/        kurulum, canlıya alma, rapor, test raporu, kararlar, günlük notlar
└── archive/     yeni plandan önceki çalışmalar (derlenmez)
```

## Hızlı başlangıç

Ayrıntılı ve adım adım: **[docs/setup.md](docs/setup.md)**. Özet:

```bash
cp .env.example .env                       # şifreleri doldurun (setup.md adım 2)
docker compose up -d sqlserver
python3 scripts/migrate.py all             # şema + örnek veri + SQL testleri
python3 scripts/migrate.py app-user        # az yetkili uygulama kullanıcısı
cd backend && SPRING_PROFILES_ACTIVE=demo ./mvnw spring-boot:run
cd frontend && npm ci && npm run dev       # http://localhost:5173
```

## Belgeler

| Belge | İçerik |
| --- | --- |
| [docs/setup.md](docs/setup.md) | Yeni bilgisayarda geliştirme kurulumu |
| [docs/deploy.md](docs/deploy.md) | Canlı ortam: Mac + Docker + Cloudflare, yedek, canlı kontrol listesi |
| [docs/surum-notlari.md](docs/surum-notlari.md) | v1.0 sürüm notları: neler var, nasıl kurulur, bilinen sınırlar |
| [docs/teslim-kontrol-listesi.md](docs/teslim-kontrol-listesi.md) | Ödev PDF'inin her maddesi: nerede, nasıl kanıtlandı |
| [docs/final-rapor.md](docs/final-rapor.md) | Proje raporu |
| [docs/test-report.md](docs/test-report.md) | Test katmanları ve iş kuralı-kanıt matrisi |
| [docs/index-benchmark.md](docs/index-benchmark.md) | İndeks performans karşılaştırması |
| [docs/savunma-notlari.md](docs/savunma-notlari.md) | Hocanın soruları ve cevapları |
| [docs/video-senaryosu.md](docs/video-senaryosu.md) | Tanıtım videosu çekim senaryosu |
| [docs/project-contract.md](docs/project-contract.md) | Teknik sözleşme: veri sözlüğü, iş kuralları, API |
| [docs/decisions.md](docs/decisions.md) | Tarihli tasarım kararları |
| [docs/handover.md](docs/handover.md) | Günlük özetler ve "nasıl anlatırım" notları |
| [docs/roadmap-18-gun.md](docs/roadmap-18-gun.md) | 18 günlük takvim |

## Sürekli entegrasyon

Her PR'da beş iş koşar (`.github/workflows/ci.yml`): backend testleri, gerçek SQL Server 2022'de
migration + SQL testleri + indeks ölçümü + tek dosyalık betiğin kurulumu, Docker imajı, frontend
derlemesi ve gerçek backend'e karşı Postman senaryoları. `main`'e birleşen kod Mac'teki
self-hosted runner ile otomatik yayınlanır (`.github/workflows/deploy.yml`).

## Lisans

Eğitim amaçlıdır. Tüm misafir ve ödeme verileri sentetiktir; ödemeler demo amaçlıdır, gerçek
tahsilat yapılmaz.
