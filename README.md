# Anadolu Hotels — Otel Rezervasyon ve Konaklama Yönetim Sistemi

Veritabanı Yönetim Sistemleri dersi (2026–2027) dönem projesi. Dört şehirde (İstanbul, Ankara, Sivas, Çankırı) şubesi olan bir otel zincirinin oda, rezervasyon, konaklama, ödeme, ek hizmet, temizlik ve personel süreçlerini yönetir. Kritik iş kuralları **veritabanı seviyesinde** (constraint, trigger, stored procedure, view, transaction) uygulanır.

**Geliştiriciler:** [Mehmet Alp ARSLAN](https://github.com/arslan468) · [Efe Burak TİRYAKİ](https://github.com/EfeBurak-Tiryaki)

**Teslim:** 25 Aralık 2026

## Teknolojiler

| Katman | Teknoloji |
| --- | --- |
| Veritabanı | Microsoft SQL Server 2022 (T-SQL: trigger, stored procedure, view, transaction, indeks) |
| Backend | Java 21, Spring Boot 4.1, Spring Security (JWT), JPA + JdbcTemplate |
| API dokümanı | springdoc-openapi (Swagger UI), Postman koleksiyonu |
| Frontend | React + TypeScript + Vite, Recharts |
| CI | GitHub Actions (backend build + SQL Server 2022 servis konteynerinde SQL testleri) |
| Canlı ortam | Docker + Cloudflare Tunnel (backend, SQL Server), Cloudflare Pages (frontend) |

## Depo yapısı

```
.
├── backend/            # Spring Boot uygulaması (Entity / Repository / Service / Controller)
├── database/           # migration'lar, seed, SQL testleri, benchmark   (2. günden itibaren)
├── frontend/           # React uygulaması                               (13. günden itibaren)
├── scripts/            # migrate.py, örnek veri üreticisi
├── postman/            # Postman koleksiyonu ve ortamı
├── docs/               # sözleşme, yol haritası, kararlar, ER, rapor
└── archive/            # yeni plandan önceki çalışmalar (derlenmez)
```

## Belgeler

- [docs/roadmap-18-gun.md](docs/roadmap-18-gun.md) — 18 günlük takvim, günlük iki commit
- [docs/project-contract.md](docs/project-contract.md) — teknik sözleşme: veri sözlüğü, iş kuralları, API ve dosya planı
- [docs/decisions.md](docs/decisions.md) — sözleşmeden sapan tarihli kararlar
- [docs/handover.md](docs/handover.md) — her günün özeti ve "bunu nasıl anlatırım" notları

## Ders gereksinimleri ve durum

| Gereksinim | Plan | Durum |
| --- | --- | --- |
| 13 zorunlu tablo, 3NF, ER diyagramı | `database/migrations/V001–V002`, `docs/er-diagram.mmd` | Planlandı (2–3. gün) |
| ≥3 trigger (çakışma, oda durumu, işlem logu) | `V003`, `V004` | Planlandı (4., 7. gün) |
| ≥3 stored procedure (boş oda, konaklama tutarı, aylık rapor) | `V003–V005` | Planlandı (5., 7., 8. gün) |
| ≥2 view (bugünkü giriş/çıkış, oda durumu) | `V005` | Planlandı (8. gün) |
| Check-out transaction + ROLLBACK | `usp_check_out` | Planlandı (7. gün) |
| İndeks ve performans karşılaştırması | `database/benchmark`, `docs/index-benchmark.md` | Planlandı (8. gün) |
| Örnek veri (20 oda, 50 misafir, 200 rezervasyon) | `scripts/generate_demo_data.py` | Planlandı (6. gün) |
| REST API, katmanlı mimari, JWT, 3 rol | `backend/` | İskelet hazır (1. gün) |
| Misafir / resepsiyon / yönetici ekranları | `frontend/` | Planlandı (13–15. gün) |
| Postman/Swagger, test raporu, video | `postman/`, `docs/` | Planlandı (16–18. gün) |

## Yerelde çalıştırma

Backend iskeleti (veritabanı gerektirmeyen build ve testler):

```bash
cd backend
./mvnw -B verify
```

Veritabanı kurulumu, migration ve frontend komutları ilgili günlerde [docs/setup.md](docs/setup.md) dosyasına eklenecek.

## Lisans

Bu proje eğitim amaçlıdır. Tüm misafir ve ödeme verileri sentetiktir; ödemeler demo amaçlıdır ve gerçek tahsilat yapılmaz.
