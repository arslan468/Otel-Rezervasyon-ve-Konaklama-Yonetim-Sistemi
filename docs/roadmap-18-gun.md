# 18 günlük yol haritası

Her gün, işin konusunu anlatan bir dalda (ör. `feat/rezervasyon-cakisma-trigger`) bir **Alp** (Mehmet Alp ARSLAN) ve bir **Efe** (EfeBurak-Tiryaki) commit'i atılır, PR açılır ve **merge commit** ile `main`'e alınır (squash yok). Commit'ler geriye tarihlenmez. Ayrıntılı teknik kurallar `project-contract.md`, sapmalar `decisions.md` dosyasındadır.

Veritabanı 8. gün, backend 12. gün, frontend 15. gün sonunda biter; 16–18. günler test, rapor ve tampondur. 25 Aralık teslim günüdür.

| Gün | Tarih | Alp | Efe |
| --- | --- | --- | --- |
| 1 | 7 Ara Pzt | `chore: repo iskeleti` — README, .gitignore, PR şablonu, sözleşme, kararlar, arşiv | `chore(api): spring boot iskeleti` — pom, wrapper, health, hata biçimi, güvenlik başlangıcı, CI |
| 2 | 8 Ara Sal | `chore(db): bootstrap, migrate.py ve CI'da SQL Server` | `feat(db): V001 katalog tabloları` |
| 3 | 9 Ara Çar | `feat(db): V002 işlem tabloları` | `feat(db): katalog seed ve ilk ER` |
| 4 | 10 Ara Per | `feat(db): çakışma trigger'ı` + `tests/02_overlap.sql` | `feat(db): IslemLog ve doğrulama trigger'ları` |
| 5 | 11 Ara Cum | `feat(db): boş oda arama ve rezervasyon oluşturma` + `tests/03_pricing.sql` | `feat(db): ödeme, iptal, süre dolumu, no-show prosedürleri` |
| 6 | 12 Ara Cmt | `feat(db): örnek veri üreticisi` (otel başına 20 oda / 50 misafir / 200 rezervasyon) | `chore(deploy): Mac'te docker-compose ve Cloudflare Tunnel` |
| 7 | 13 Ara Paz | `feat(db): check-in ve oda durumu trigger'ı`, hizmet ekle/iptal | `feat(db): konaklama toplamı ve check-out TRANSACTION` + `tests/04_checkout_rollback.sql` |
| 8 | 14 Ara Pzt | `feat(db): view'lar ve aylık/dönem raporları` + `tests/05` | `perf(db): indeksler ve benchmark` + `docs/index-benchmark.md` |
| 9 | 15 Ara Sal | `feat(api): entity'ler ve ProcedureExecutor` | `feat(auth): JWT, register/login/me, rol yetkileri` |
| 10 | 16 Ara Çar | `feat(api): katalog ve yönetici CRUD` | `feat(api): personel yönetimi, demo hesaplar` + AuthIntegrationTest |
| 11 | 17 Ara Per | `feat(api): müsaitlik, rezervasyon, ödeme, iptal, geçmiş` + süre dolumu job'ı | `feat(api): resepsiyon — günlük liste, check-in, hizmet, check-out, temizlik` |
| 12 | 18 Ara Cum | `feat(api): rapor ve işlem geçmişi API, Swagger` | `ci(deploy): Mac'te self-hosted runner ile otomatik deploy` — `api.otel` canlı |
| 13 | 19 Ara Cmt | `feat(web): frontend altyapısı`, Cloudflare Pages bağlantısı | `feat(web): genel sayfalar` — ana sayfa, otel, arama, giriş, kayıt; `otel` canlı |
| 14 | 20 Ara Paz | `feat(web): misafir rezervasyon, demo ödeme, iptal, geçmiş` | `feat(web): resepsiyon ekranları` |
| 15 | 21 Ara Pzt | `feat(web): yönetici CRUD ekranları` | `feat(web): rapor grafikleri ve işlem geçmişi` |
| 16 | 22 Ara Sal | `feat(mail): rezervasyon onay e-postası (outbox)` + entegrasyon testleri | `test: Postman final koleksiyonu` + `docs/test-report.md` |
| 17 | 23 Ara Çar | `docs: canlıda uçtan uca kontrol, README, setup, final ER` | `docs: final rapor ve video senaryosu` |
| 18 | 24 Ara Per | `chore: son düzeltmeler ve teslim kontrol listesi` | `docs: video ve canlı site linki, sürüm etiketi v1.0` |

## Kesme sırası (zaman daralırsa)

1. E-posta gönderimi
2. Rapor grafikleri
3. Geç çıkış ücreti
4. 30 dakikalık rezervasyon blokajı (doğrudan ödeme + onay olur)
5. 4 otel yerine 1 otel

Zorunlu tablo, trigger, prosedür, view, transaction, indeks, JWT ve üç rol ekranı hiçbir durumda kesilmez.
