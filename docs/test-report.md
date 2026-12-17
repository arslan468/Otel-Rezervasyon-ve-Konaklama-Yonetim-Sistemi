# Test raporu

Son güncelleme: 16. gün (15 Aralık 2026). Bu rapor sistemin nasıl test edildiğini, hangi iş
kuralının hangi testle kanıtlandığını ve testlerin nasıl çalıştırılacağını anlatır.

## 1. Test katmanları

Her PR'da GitHub Actions'ta beş iş paralel koşar (`.github/workflows/ci.yml`). Biri bile
kırmızıysa PR birleştirilmez.

| Katman | Ne test eder | Araç | Sayı | CI işi |
| --- | --- | --- | --- | --- |
| Veritabanı | Şema, kısıtlar, trigger'lar, stored procedure'ler, view'lar, indeksler, ROLLBACK | Gerçek SQL Server 2022 + `scripts/migrate.py test` | 14 dosya | `database` |
| İndeks ölçümü | İndeksin okunan sayfa sayısını gerçekten düşürdüğü | `migrate.py benchmark` (60.000 satır) | 1 betik | `database` |
| Backend birim | Servis kuralları, hata çevirisi, JWT, rol kuralları, işler (job) | JUnit 5, Mockito, `@WebMvcTest` | 119 | `backend` |
| API uçtan uca | Gerçek backend + gerçek veritabanı üzerinde senaryolar | Postman koleksiyonu + newman | 41 istek | `api` |
| Frontend | Sıkı TypeScript tip denetimi ve derleme | `tsc -b` + Vite | derleme | `frontend` |
| Paketleme | Docker imajı ve `docker-compose.yml` geçerliliği | Docker | 2 adım | `docker` |

Neden H2 gibi sahte veritabanı yok? Trigger, stored procedure ve kilit davranışı (UPDLOCK,
READPAST, XACT_ABORT) yalnızca gerçek SQL Server'da doğru test edilir.

## 2. İş kuralı ve kanıt matrisi

| İş kuralı | Kanıtlayan test |
| --- | --- |
| Aynı oda aynı geceye iki kez satılamaz | SQL `04_reservation_overlap`, Postman 03 "Odalar dolana kadar blokaj -> 409" |
| Blokaj 30 dk, sonra EXPIRED; süresi geçmiş blokaj ödenemez (410) | SQL `07_payment_cancel_expire`, `ReservationExpiryJobTest` |
| Ödeme tutarı tam eşit olmalı; hata olursa hiçbir şey yazılmaz | SQL `07`, Postman 03 "Ödeme YANLIŞ tutar" + "Kanıt: hâlâ PENDING" |
| Aynı ödeme iki kez = tek tahsilat (idempotent) | SQL `07`, Postman 03 "Aynı ödeme tekrar" |
| İptal: girişe 24 saatten fazla varsa %50 iade, bölünmüş ödemede orantılı | SQL `07`, `PaymentServiceTest` |
| No-show yalnız personel, ertesi gün 14.00'ten sonra | SQL `07` (erken 51003, misafir 51007) |
| Check-in yalnız ödenmiş rezervasyona ve hazır odaya | SQL `09_check_in_and_services` |
| Check-out tek transaction; hata olursa hiçbir şey değişmez | SQL `10_check_out_and_rollback` (önce/sonra kanıtı), Postman 04 "Check-out YANLIŞ tutar" + Kanıt 1–4 |
| Geç çıkış ücreti = son gece × 2 | SQL `10` |
| Oda durumu yalnız trigger'larla değişir (OCCUPIED, CLEANING, AVAILABLE) | SQL `09`, `10` |
| Rezervasyon ve ödeme değişiklikleri audit_logs'a yazılır | SQL `05_audit_and_validation`, `AuditServiceTest` |
| Sezon fiyatları çakışamaz | SQL `05`, `AdminCatalogServiceTest` |
| Kimliksiz istek 401, yanlış rol 403 | `SecurityRulesTest`, Postman 02 |
| Kurcalanmış JWT reddedilir (imza, rol, alg=none) | `JwtTokenServiceTest`, Postman 02 |
| SQL hata kodu doğru HTTP durumuna çevrilir (51001 -> 409 ...) | `SqlErrorTranslatorTest`, `GlobalExceptionHandlerTest` |
| Onay e-postası kuyruğu: tek sahiplenme, 3 deneme, SENT kuralı | SQL `13_email_outbox`, `EmailOutboxJobTest` |
| Rapor view'ları ve dönem raporu doğru toplar | SQL `11_reports_views`, `ReportServiceTest` |
| Demo verisi tutarlı (800 rezervasyon) | SQL `08_demo_data_integrity` |
| İndeksler var ve okuma sayısını düşürür | SQL `12_indexes`, `docs/index-benchmark.md` |
| Kullanılmış katalog/personel kaydı silinemez, kullanılmamış silinir | Postman 05, `AdminCatalogServiceTest`, `StaffServiceTest` |
| Entity'ler şemayla uyumlu (açılışta `ddl-auto: validate`) | `EntityMappingTest`; CI `api` işinde backend'in gerçek veritabanıyla açılması |

## 3. Postman koleksiyonu

Ayrıntı ve kurulum: `postman/README.md`. Klasörler:

1. **Sağlık ve giriş (5 istek):** health, üç demo rolüyle giriş, yeni misafir kaydı.
2. **Yetki (8 istek):** token yok 401; imzası, rolü ve algoritması kurcalanmış üç token 401;
   üç yanlış rol 403; kontrol isteği 200.
3. **Rezervasyon, ödeme ve 409 (10 istek):** arama, blokaj, yanlış tutar 400 ve durumun
   değişmediği, doğru ödeme, idempotent tekrar, odalar dolana kadar blokaj ve 409, boş oda kalmadığı.
4. **Check-out ROLLBACK (9 istek):** açık konaklama, hesap, yanlış tutarla check-out 400, dört
   kanıt isteği, isteğe bağlı doğru check-out.
5. **Yönetici silme (9 istek):** kullanılmamış deneme sezonu açılır; eski version ile silme 409,
   doğru version ile 204, tekrar silme 404; deneme odası eklenip silinir (201, 204); rezervasyonu
   olan oda tipini silme 409 IN_USE (FK);
   resepsiyonist aynı ucu dener, 403.

Koleksiyon her çalıştırmada 120–300 gün sonrası arasında rastgele bir gün seçer. Böylece demo
verisiyle çakışmaz ve art arda çalıştırılabilir.

## 4. Testleri çalıştırma

| Ne | Komut |
| --- | --- |
| Backend birim testleri | `cd backend && ./mvnw verify` |
| SQL testleri (SQL Server açıkken) | `python3 scripts/migrate.py test` |
| Kurulum + seed + test birlikte | `python3 scripts/migrate.py all` |
| İndeks ölçümü | `python3 scripts/migrate.py benchmark` |
| Postman | `npx newman run postman/anadolu-hotels.postman_collection.json -e postman/anadolu-hotels.postman_environment.json --env-var "demoPassword=..."` |
| Frontend | `cd frontend && npm ci && npm run build` |

## 5. Sonuçlar

Tüm işlerin sonucu her PR'ın **Checks** sekmesinde görünür. `database` işinin günlüğünde her SQL
test dosyası bir özet satırı yazar (ör. `10 rollback kanıtı: önce [...] sonra [...]`). `api`
işinin günlüğünde newman her isteğin beklentilerini tek tek listeler.

Frontend ekranları ayrıca her gün yerelde Playwright ile açılıp ana akışlar elle kontrol edildi
(misafir ödeme, resepsiyon check-out, yönetici katalog). Bu kontroller CI'da otomatik değildir.

## 6. Bilinen sınırlar

- Frontend için otomatik bileşen testi yoktur. Güvence tip denetimi ve uçtan uca API testleridir.
- E-posta gönderimi CI'da kapalıdır (`MAIL_ENABLED=false`). Gerçek Gmail gönderimi yalnız
  canlıda, `.env`'de uygulama şifresi tanımlanınca çalışır. Kuyruk mantığı SQL ve birim testleriyle
  doğrulanır.
- Yük testi yapılmadı. Eş zamanlılık güvencesi kilit tasarımı ve veritabanı kısıtlarıyla sağlanır.
