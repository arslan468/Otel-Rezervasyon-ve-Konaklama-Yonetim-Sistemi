# Günlük devir notları

Her gün iki commit'ten sonra güncellenir. "Nasıl anlatırım" kısmı sunum hazırlığıdır: iki üye de her günün notunu okuyup açıklayabilmelidir.

## Gün 1 — 7 Aralık 2026

**Alp:** Depo yeni plana göre düzenlendi. Eski çalışmalar `archive/` altına taşındı; README, `.gitignore`, `.env.example`, PR şablonu, teknik sözleşme (`docs/project-contract.md`), 18 günlük yol haritası ve kararlar eklendi.

**Efe:** `backend/` altında Spring Boot 4.1 iskeleti: Maven Wrapper, `/api/v1/health`, ortak hata biçimi (`ApiError`), sayfalama tipi, enum'lar, başlangıç güvenlik ayarı (yalnızca health ve Swagger açık), CI.

**Nasıl anlatırım:**
- Neden `archive/`? Git geçmişini silmeden eski PostgreSQL/Flask denemesini yeni yapıdan ayırdık.
- Güvenlik neden "varsayılan kapalı"? JWT gelene kadar (9. gün) health ve Swagger dışındaki her yol reddedilir; yanlışlıkla açık uç kalmaz.
- `ApiError` neden tek tip? Frontend bütün hataları aynı `code` / `message` alanlarından okur; SQL hata metni ve stacktrace kullanıcıya sızmaz (`GlobalExceptionHandlerTest`).
- Neden sözleşme depoda? Tablo, sütun ve JSON adları tek yerde sabit; iki kişi farklı ad kullanamaz.

**Sıradaki ilk komut (Gün 2):** `cd backend && ./mvnw -B verify`, ardından `database/bootstrap.sql` ve `scripts/migrate.py`.

## Gün 2 — 8 Aralık 2026

**Alp:** `database/bootstrap.sql` (veritabanı `Turkish_CI_AS`, uyumluluk 160, `schema_migrations`), `scripts/migrate.py` (bootstrap / migrate / seed / test / all) ve CI'da SQL Server 2022 işi. CI migration'ları iki kez çalıştırır; ikincisinde "atlandı" görülmesi idempotentliği kanıtlar.

**Efe:** `V001__catalog.sql`: 12 katalog tablosu ve tüm kısıtlar; `tests/01_catalog_schema.sql` 11 geçersiz kaydın reddedildiğini doğrular.

**Nasıl anlatırım:**
- Neden `rooms` tablosunda `hotel_id` yok? Otel, oda tipi üzerinden belli; ikinci kez saklamak geçişli bağımlılık olur (3NF ihlali). Otel içinde aynı oda numarasını 4. gündeki trigger engelleyecek.
- `users` tablosundaki `CK_users_role_link` ne yapar? GUEST yalnızca misafire, RECEPTION/ADMIN yalnızca personele bağlanabilir; yanlış bağ veritabanında reddedilir.
- Migration neden transaction içinde? Yarıda kalan bir migration tabloyu yarım bırakmaz; hata olursa hepsi geri alınır ve `schema_migrations`'a yazılmaz.
- `calendar_dates` ne işe yarar? Rezervasyonun her gecesi bu takvimden üretilecek (5. gün); `GENERATE_SERIES` SQL Server 2022 özelliğidir.

**Sıradaki ilk komut (Gün 3):** `MSSQL_PASSWORD=... python3 scripts/migrate.py all`

## Gün 3 — 9 Aralık 2026

**Alp:** `V002__transactions.sql`: rezervasyon ve konaklama tarafındaki 12 işlem tablosu (`reservations`, `reservation_guests`, `reservation_nights`, `room_night_locks`, `stays`, `stay_services`, `stay_adjustments`, `payment_operations`, `payments`, `cleaning_tasks`, `audit_logs`, `email_outbox`). `tests/02_transaction_schema.sql` 16 geçersiz kaydın reddedildiğini ve çift satışın kilit tablosunda durduğunu doğrular. Gün 1–2'deki `migrate.py`, `bootstrap.sql`, CI ve smoke testi ayrıntılı Türkçe yorumlarla yeniden yazıldı.

**Efe:** `seed/001_catalog.sql`: 4 otel (İstanbul, Ankara, Sivas, Çanakkale), 12 oda tipi, 80 oda, yaz ve yılbaşı sezon fiyatları, 4 ekstra hizmet, 3 ödeme yöntemi, olanaklar ve personel. `tests/03_catalog_seed.sql` sayıları ve fiyat katsayılarını doğrular. `docs/er-diagram.mmd` tüm tabloların ER diyagramı (Mermaid). V001, backend Java dosyaları, `application.yml` ve test 01 ayrıntılı yorumlarla güncellendi (kod değişmedi).

**Nasıl anlatırım:**
- Çift satış nasıl engelleniyor? Rezervasyonun her gecesi `room_night_locks` tablosuna `(room_id, night_date)` olarak yazılır ve bu ikili PRIMARY KEY'dir. Aynı oda aynı gece ikinci kez yazılamaz; iki kişi aynı anda denese bile biri PK ihlali alır. 4. gündeki trigger bunu okunur bir hataya (51001) çevirecek.
- Tarih aralığı neden `[check_in, check_out)`? Çıkış günü geceye dahil değildir; 10–12 Aralık rezervasyonu 10 ve 11 gecesini kilitler, 12'de aynı odaya yeni misafir girebilir.
- Fiyat neden `reservation_nights`'ta tekrar tutuluyor? Rezervasyon anındaki fiyatın fotoğrafıdır (snapshot). Sezon fiyatı sonradan değişse de eski rezervasyonun tutarı değişmez; bu 3NF ihlali değil, tarihsel kayıttır.
- `email_outbox` neden var? E-posta, rezervasyon transaction'ının içinde gönderilmez; önce tabloya yazılır, sonra zamanlanmış iş gönderir. SMTP çökse bile rezervasyon geri alınmaz (outbox deseni).
- Seed neden tekrar çalıştırılabilir? Başta 4 otel kodu varsa `RETURN` ile çıkar; CI'da iki kez çalıştırılsa da kopya veri oluşmaz.
- Uygulanmış V001'e neden dokunduk? Yalnızca yorum satırı eklendi, DDL aynı. `migrate.py` checksum tutmadığı için mevcut veritabanları etkilenmez (bkz. `docs/decisions.md`).

**Sıradaki ilk komut (Gün 4):** `MSSQL_PASSWORD=... python3 scripts/migrate.py all`, ardından `database/migrations/V003__...` (çakışma ve audit trigger'ları).

## Gün 4 — 9 Aralık 2026 (10 Aralık işi bir gün erken yapıldı)

**Alp:** `V003__reservation_inventory.sql`: `tr_reservations_inventory`. Rezervasyonun her gecesi `room_night_locks`'a otomatik yazılır; aynı oda-gece başka rezervasyondaysa `THROW 51001 'Oda bu tarihlerde dolu'`. İptal, süre dolumu ve no-show kilitleri boşaltır; tarih veya oda değişince kilitler taşınır. Durum makinesi (51003) ve değiştirilemez alan / takvim dışı tarih kontrolü (51010). `tests/04_reservation_overlap.sql` 21 vakayı beklenen hata numarasıyla dener.

**Efe:** `V004__audit_and_validation.sql`: `tr_reservations_audit` ve `tr_payments_audit` (IslemLog → `audit_logs`, JSON eski/yeni değer, `SESSION_CONTEXT` ile kullanıcı ve kaynak), `tr_payments_validate` (ödeme değiştirilemez, konaklama eşleşmesi, iade kuralları), `tr_rooms_validate` (otel içinde oda numarası tekrarı, rezervasyonlu odanın tipi), `tr_season_prices_validate` (aktif sezon çakışması). `tests/05_audit_and_validation.sql` 19 vaka.

**Nasıl anlatırım:**
- Trigger satır başına mı çalışır? Hayır, komut başına bir kez. Tek INSERT 10 satır eklerse `inserted` tablosunda 10 satır olur. Bu yüzden kodda `SELECT @id = id FROM inserted` yok; her adım JOIN ile kümeye uygulanır. Test 04 ve 05 çok satırlı INSERT'i ayrıca dener.
- `inserted` ve `deleted` nedir? Trigger içinde görülen sanal tablolar: `inserted` komuttan sonraki, `deleted` komuttan önceki satırlar. INSERT'te yalnızca `inserted`, DELETE'te yalnızca `deleted`, UPDATE'te ikisi de dolu. Audit trigger'ı ikisini FULL OUTER JOIN ile birleştirip işlem türünü bulur.
- Kontrol trigger'da varken PK neden hâlâ gerekli? İki oturum aynı anda "oda boş mu?" diye bakarsa ikisi de boş görebilir. Trigger kontrolü `UPDLOCK, HOLDLOCK` ile okuyarak bunu daraltır; yine de yarış olursa `room_night_locks` PK'si ikinci INSERT'i reddeder. 51001 okunur mesaj içindir, PK son güvencedir.
- 10–13 Aralık rezervasyonu 13–15 Aralık rezervasyonuyla çakışır mı? Hayır. Aralık `[giriş, çıkış)`; 13 Aralık gecesi ilk rezervasyona ait değildir. Test 04 "komşu tarih" vakaları bunu kanıtlar.
- Log neden trigger ile? SSMS'ten yapılan elle değişiklik de loglanır. Log aynı transaction'dadır; ROLLBACK olursa log da geri alınır (test 05 son vaka, `SAVE TRANSACTION`).
- Trigger işlemi kimin yaptığını nereden biliyor? Backend her istekte `sp_set_session_context 'actor_user_id'` çağıracak; trigger `SESSION_CONTEXT` ile okur. Değer yoksa `source = 'DATABASE'`.
- Otel içinde aynı oda numarası neden UNIQUE ile değil trigger ile engelleniyor? `rooms` tablosunda `hotel_id` yok (3NF: otel oda tipinden bulunur). UNIQUE kısıtı başka tablodaki sütunu kullanamaz.
- Ödeme neden değiştirilemez? Muhasebe kuralı: yanlış tahsilat düzeltilmez, iade satırıyla dengelenir. Tek istisna ön ödemenin check-in'de konaklamaya bağlanmasıdır (`stay_id` NULL'dan doluya).

**Sıradaki ilk komut (Gün 5):** `MSSQL_PASSWORD=... python3 scripts/migrate.py all`, ardından `V005__...` (boş oda arama, rezervasyon oluşturma, ödeme/iptal/süre dolumu prosedürleri).

## Gün 5 — 10 Aralık 2026

**Alp:** `V005__availability_and_hold.sql`: `usp_find_available_rooms` (boş oda arama ve toplam tutar), `usp_create_reservation_hold` (en küçük numaralı boş oda, 30 dakikalık PENDING, gece fiyatı snapshot'ı), yardımcılar `fn_night_prices`, `fn_actor_can_act`, `fn_istanbul_now` ve `seq_reservation_code`. `tests/06_availability_and_pricing.sql` 17 vaka.

**Efe:** `V006__payment_cancel_expire.sql`: `usp_pay_reservation` (tek/bölünmüş demo ödeme, CONFIRMED, e-posta kuyruğu), `usp_cancel_reservation` (%50 / %0 iade, orantılı dağıtım), `usp_expire_reservations`, `usp_mark_no_show`. `tests/07_payment_cancel_expire.sql` 23 vaka.

**Nasıl anlatırım:**
- Rezervasyon oluşturma neden tek transaction? Rezervasyon satırı, oda-gece kilitleri (trigger) ve gece fiyatları birlikte yazılmalı. Biri hata verirse `XACT_ABORT ON` + `CATCH`'teki `ROLLBACK` hepsini geri alır; kilidi olup fiyatı olmayan yarım rezervasyon kalmaz.
- `sp_getapplock` ne işe yarıyor? Satır değil, adını bizim verdiğimiz mantıksal bir kaynağı kilitler (`inventory:roomtype:5`). Aynı oda tipine aynı anda iki rezervasyon isteği gelirse ikincisi birincinin bitmesini bekler; son odayı iki kişi birden alamaz. Yine de son güvence V003'teki PK'dir.
- Fiyat nasıl hesaplanıyor? Her gece için o geceyi kapsayan aktif sezon varsa sezon fiyatı, yoksa temel fiyat (`fn_night_prices`). Aralıklar `[başlangıç, bitiş)`. Bulunan fiyat `reservation_nights`'a yazılır; yönetici sonradan fiyatı değiştirse de rezervasyonun tutarı değişmez (test 06 "snapshot").
- Neden inline tablo fonksiyonu (TVF)? Arama ve rezervasyon aynı formülü kullansın; inline TVF sorguya gömülerek optimize edilir, scalar fonksiyon gibi satır satır çalışmaz.
- Süresi dolmuş blokaj ne zaman temizlenir? Üç yerde: dakikalık iş (`usp_expire_reservations`), yeni rezervasyonun başında (aynı oda tipi için) ve aramada (süresi dolmuş PENDING engel sayılmaz). Uygulama kapalıyken bile arama doğru sonuç verir.
- Aynı ödeme iki kez gelirse? İkinci çağrı CONFIRMED + mevcut ROOM_PAYMENT işlemini görür ve yeni tahsilat yapmadan sonucu döndürür. Arka planda `UNIQUE(reservation_id, operation_type)` ikinci işlemi zaten engeller.
- İade nasıl dağıtılıyor? 1200 + 800 ödenmişse 1000 iade 600 + 400 olarak, her biri kendi asıl ödemesine bağlı yazılır. Yuvarlamadan kalan kuruş son satıra eklenir; toplam her zaman tam tutar (test 07 "kuruş farkı").
- E-posta neden hemen gönderilmiyor? Outbox deseni: kuyruğa yazmak onay transaction'ının parçası; SMTP çökse bile ödeme geri alınmaz, iş daha sonra tekrar dener.
- Saat dilimi? Olay zamanları UTC. "Bugün" ve 14.00 giriş saati İstanbul'a göre; Türkiye 2016'dan beri sabit UTC+3 olduğu için `DATEADD(hour, 3, ...)` yeterli.

**Henüz yok:** konaklayan kişi listesi (`usp_set_reservation_guests`) 11. günde API ile birlikte; ödeme şu an kişi listesini şart koşmuyor.

**Sıradaki ilk komut (Gün 6):** `MSSQL_PASSWORD=... python3 scripts/migrate.py all`, ardından örnek veri üreticisi (Alp) ve Mac'te docker-compose + Cloudflare Tunnel (Efe).

## Gün 6 — 10 Aralık 2026 (11 Aralık işi bir gün erken yapıldı)

**Alp:** `seed/002_demo_data.sql`: 4 otel için 200 misafir ve 800 rezervasyon (otel başına 200), bugünden ~60 gün öncesinden ~40 gün sonrasına; 7 durumun hepsi, ödemeler, %50 iadeli iptaller, konaklamalar, ek hizmetler, check-out ödemeleri. `tests/08_demo_data_integrity.sql` tablolar arası tutarlılığı kontrol eder.

**Efe:** `backend/Dockerfile` (iki aşamalı derleme, root olmayan kullanıcı), `docker-compose.yml` (SQL Server 2022 + backend + cloudflared), `.env.example`'a compose değişkenleri, `docs/deploy.md` (Mac'te adım adım kurulum). CI'a "Docker imajı ve compose doğrulama" işi eklendi.

**Nasıl anlatırım:**
- Demo verisi neden RAND() ile değil? Formülle (`oda id`, sıra `k` ve `%`) üretiliyor: her kurulumda aynı dağılım çıkar, hata tekrar üretilebilir. Tarihler bugüne göreli, böylece demo hangi gün yapılırsa yapılsın geçmiş ve gelecek dolu.
- Aynı odada çakışma nasıl önlendi? Her odanın rezervasyonları sırayla diziliyor; sonraki giriş, öncekilerin (gece + boşluk) kümülatif toplamı kadar ileride (`SUM() OVER (PARTITION BY room_id ORDER BY k)`, window function). Boşluk en az 4 gün olduğu için çakışma olamaz; olsa V003 trigger'ı zaten reddederdi.
- Demo veri kurallardan kaçıyor mu? Hayır. Trigger'lar açık: her rezervasyon PENDING doğuyor ve durum makinesiyle ilerliyor, kilitler trigger'dan geliyor, iade kuralını V004 denetliyor. Audit kaynağı `SEED`.
- Docker'da neden iki aşamalı imaj? Derleme aşamasında JDK ve Maven var; son imajda sadece JRE ve jar. İmaj küçük, içinde derleyici ve kaynak kod yok.
- Veritabanı internete açık mı? Hayır. Port `127.0.0.1:1433`'e bağlı; dışarıdan yalnızca Cloudflare Tunnel üzerinden backend API'ye ulaşılıyor. Backend de `sa` ile değil, az yetkili `otel_app` ile bağlanıyor.
- Cloudflare Tunnel nasıl çalışıyor? Mac'teki cloudflared, Cloudflare'e dışarı doğru kalıcı bir bağlantı açıyor; `otel-api` Worker'ı Workers VPC ile bu bağlantının içinden `backend:8080`'e ulaşıyor (tünelin genel adresi yok, bkz. docs/deploy.md). Port açmak, sabit IP veya sertifika gerekmiyor; HTTPS'i Cloudflare sağlıyor.

**Bekleyen (kullanıcıyla):** Alan adı, Cloudflare hesabı ve Mac'te Docker Desktop + Rosetta kurulumu; ardından `docs/deploy.md` adımları. 7. gündeki check-in/out trigger'ları gelince demo verisinin konaklama ve oda durumu kısmı onlara göre güncellenecek.

**Sıradaki ilk komut (Gün 7):** `MSSQL_PASSWORD=... python3 scripts/migrate.py all`, ardından check-in / check-out ve oda durumu trigger'ı.

## Gün 7 — 11 Aralık 2026 (12 Aralık işi bir gün erken yapıldı)

**Alp:** `V007__check_in_and_services.sql`: `tr_stays_room_status` (check-in → oda OCCUPIED, check-out → oda CLEANING + PENDING temizlik işi; dolu/temizlikteki odaya giriş ve yapılmış check-out'u geri almak engelli), `usp_check_in`, `usp_add_stay_service`, `usp_void_stay_service`. Test: `tests/09_check_in_and_services.sql` (19 vaka).

**Efe:** `V008__check_out.sql`: `fn_stay_bill` (hesap), `usp_calculate_stay_total`, `usp_check_out` (tek TRANSACTION), `tr_cleaning_tasks_room_status` (temizlik DONE → oda AVAILABLE). Test: `tests/10_check_out_and_rollback.sql` (17 vaka + rollback kanıtı). Demo verisinin konaklama bölümü yeni trigger'lara göre tur tur yeniden yazıldı; `tests/08`'e temizlik ve oda durumu kontrolleri eklendi.

**Nasıl anlatırım:**
- Oda durumunu kim değiştiriyor? Uygulama değil, trigger'lar. Konaklama satırı eklenince oda OCCUPIED, çıkış zamanı yazılınca CLEANING ve otomatik temizlik işi, temizlik DONE olunca AVAILABLE. Kural veritabanında olduğu için SSMS'ten elle yapılan check-out da aynı sonucu verir.
- Check-out neden tek TRANSACTION? Geç çıkış ücreti, ödeme satırları, çıkış zamanı, temizlik işi ve COMPLETED durumu birlikte doğru olmalı. Biri olmazsa hepsi geri alınır (`SET XACT_ABORT ON` + `BEGIN TRY ... CATCH ROLLBACK`).
- Bunu nasıl kanıtladınız? `tests/10`'un B bölümü gerçek bir konaklama kurar, temizlik işi açılırken her zaman hata veren geçici bir trigger ekler ve check-out'u çağırır. Hata 50999 gelir ve ödeme sayısı/toplamı, geç çıkış satırı, rezervasyon ve oda durumu önce ve sonra birebir aynıdır. CI günlüğünde "10 rollback kanıtı: önce [...] sonra [...]" satırı görünür.
- Hesap formülü: oda (gece fiyatı snapshot'larının toplamı) + aktif hizmetler (adet x birim fiyat, VOID hariç) + ek ücretler − (tahsilatlar − iadeler). Her toplam ayrı `CROSS APPLY`'da; tek JOIN satırları çoğaltıp toplamı şişirirdi.
- Ödeme tutarını kim belirliyor? Sunucu. İstemcinin gönderdiği parçaların toplamı bakiyeye tam eşit değilse 51004.
- Geç çıkış: son gecenin anlaşılan fiyatı x 2, bir kez. Aynı gün odaya girecek onaylı ya da süresi dolmamış blokajlı misafir varsa 51001.
- Erken çıkış: iade yok; ama bugünden sonraki gecelerin kilitleri silinir, oda o tarihlere yeniden satılabilir. Gece fiyatları geçmiş kayıt olarak kalır.

**Sıradaki ilk komut (Gün 8):** `MSSQL_PASSWORD=... python3 scripts/migrate.py all`, ardından raporlama view'ları (Alp) ve indeksler + ölçüm (Efe).

## Gün 8 — 11 Aralık 2026 (13 Aralık işi iki gün erken yapıldı)

**Alp:** `V009__reporting_views.sql`. Dört view: bugünkü giriş/çıkış, oda operasyon durumu, rezervasyon bakiyesi, temizlik süreleri. Rapor fonksiyonları: `fn_report_period` (doluluk, net tahsilat, konaklama geliri, iptal oranı), oda tipine göre tahsilat, en çok kullanılan hizmetler. Procedure'ler: `usp_report_period` ve `usp_report_monthly`, ikisi de yalnızca yöneticiye açık. Test: `tests/11_reports_views.sql`, elle hesaplanmış fixture ile.

**Efe:** `V010__performance_indexes.sql` (14 indeks), `database/benchmark/index_comparison.sql` (ayrı veritabanında 60.000 satır, önce/sonra ölçüm), `migrate.py benchmark` komutu ve CI adımı, `tests/12_indexes.sql`, `docs/index-benchmark.md` (gerçek CI ölçümleri).

**Nasıl anlatırım:**
- View mi, fonksiyon mu, procedure mü? View parametre almaz; "şu an" listeleri için kullanılır (bugünkü girişler, oda durumu). Rapor tarih ve otel parametresi istediği için inline tablo fonksiyonu olarak yazıldı; JOIN'lenebilir ve aylık rapor aynı fonksiyonu 12 kez çağırır. Yetki ve doğrulama gereken API çağrıları procedure'den geçer.
- Doluluk: dolu oda-gece / kapasite oda-gece. Kapasite her gece açılmış oda sayısıdır; dolu gece gerçek giriş-çıkış aralığından sayılır (çıkış günü hariç, erken çıkanın kalan geceleri sayılmaz).
- Net tahsilat ile konaklama geliri neden farklı? Biri paranın girdiği gün (ön ödeme, iade günü), diğeri konaklamanın bittiği gün. Aynı ay için farklı çıkmaları normal.
- JOIN çarpılması: iki ödeme ve bir hizmet aynı JOIN'de toplanırsa tutar katlanır. Her toplam ayrı alt sorguda hesaplanır; test 11 bunu 1300 ve 1800 ile kanıtlar.
- Sargable: `created_at >= DATEADD(hour, -3, @from)`. Sütun fonksiyona sokulursa indeks seek yapamaz.
- İndeks kanıtı: müsaitlik sorgusu 521 sayfadan 3 sayfaya, misafir geçmişi 521 sayfadan 2 sayfaya indi (STATISTICS IO). Scan yerine seek yapılıyor.

**Sıradaki ilk komut (Gün 9):** `MSSQL_PASSWORD=... python3 scripts/migrate.py all`, ardından backend'de JWT girişi ve rollerin bağlanması.

## Gün 9 — 12 Aralık 2026 (takvim 3 gün önde)

**Alp:** Backend kimlik doğrulama. `JwtConfig` (HS256 imza, BCrypt), `JwtTokenService` (sub = kullanıcı id, role, 60 dk), `SecurityConfig` (rol kuralları: `/admin/**` ADMIN, `/reception/**` RECEPTION/ADMIN, geri kalan API giriş ister), `RestSecurityHandlers` (JSON 401/403), `AuthController` (`POST /auth/login`, `POST /auth/register`, `GET /auth/me`), `UserAccountRepository`, `CurrentUserService`, `DemoAccountInitializer` (`demo` profili, `DEMO_PASSWORD`).

**Efe:** Veritabanı köprüsü ve public katalog. `ProcedureExecutor` (her çağrıda `SESSION_CONTEXT` actor/source ayarla, çalıştır, finally'de temizle), `SqlErrorTranslator` (51001..51010 ve UNIQUE/deadlock → HTTP kodu), `CatalogController` (`GET /hotels`, `/hotels/{id}`, `/hotels/{id}/room-types`, `/availability`), `CatalogService`, `CatalogQueryRepository`; `GlobalExceptionHandler`'a parametre hataları için 400.

**Demo hesapları (sunum):** `yonetici@anadoluhotels.local`, `resepsiyon.ist|ank|siv|cnk@anadoluhotels.local`, `misafir@anadoluhotels.local`. Parola Mac'teki `.env` içindeki `DEMO_PASSWORD`; repoda yok.

**Nasıl anlatırım:**
- Kimlik doğrulama ile yetkilendirme farkı: JWT "kimsin?" sorusunu cevaplar (imza + süre). "Bunu yapabilir misin?" sorusunu yol kuralları (rol) ve procedure içindeki `fn_actor_can_act` (sahiplik/otel) cevaplar.
- JWT şifreli mi? Hayır, Base64. İmza yalnızca değiştirilemediğini garanti eder; bu yüzden içinde yalnızca kullanıcı id'si ve rol var.
- Hesap pasifleştirilirse? Her istekte `CurrentUserService` kullanıcıyı veritabanından okur; token süresi dolmasa da erişim kesilir.
- Yanlış e-posta ve yanlış parola neden aynı hata? Saldırgan hangi e-postaların kayıtlı olduğunu öğrenemesin.
- `SESSION_CONTEXT` neden temizleniyor? Bağlantı havuzu bağlantıyı başka isteğe verir; temizlenmezse audit log'a önceki kullanıcının id'si yazılırdı.
- Procedure hatası nasıl HTTP koduna dönüşüyor? `THROW 51001` → sürücü `SQLException.getErrorCode() = 51001` → `SqlErrorTranslator` → 409 `ROOM_UNAVAILABLE`, mesaj bizim Türkçe metnimiz. Diğer SQL hataları 500 olur ve SQL metni dışarı çıkmaz.

**Sıradaki ilk komut (Gün 10):** `./mvnw -B verify` (backend), ardından rezervasyon (hold), ödeme ve iptal endpoint'leri.

## Gün 10 — 12 Aralık 2026 (takvim 4 gün önde)

**Alp:** Rezervasyon uçları. `ReservationController` (`POST /reservations` 201, `GET /reservations/{id}`, `GET /me/reservations?scope=ACTIVE|PAST|ALL&page=&size=`, `GET /payment-methods`), `ReservationService` (rezervasyon sahibi seçimi, görüntüleme yetkisi), `ReservationQueryRepository` (`usp_create_reservation_hold` çağrısı, ayrıntı/liste sorguları), `ReservationDtos`; `SecurityConfig`'e `/api/v1/me/**` yalnız GUEST kuralı.

**Efe:** Demo ödeme ve iptal. `PaymentController` (`POST /reservations/{id}/demo-payment`, `POST /reservations/{id}/cancel`), `PaymentService` (parçaları JSON'a çevirip `usp_pay_reservation`'a verir), `PaymentRepository` (`usp_pay_reservation`, `usp_cancel_reservation`, işlem no, `vw_reservation_balance` net ödenen), `PaymentDtos`.

**Testler:** Backend 61 test (24 yeni): `ReservationServiceTest`, `ReservationControllerTest`, `ReservationQueryRepositoryTest`, `PaymentServiceTest`, `PaymentControllerTest`.

**Uçtan uca akış (Postman / frontend):**
1. `POST /auth/login` (misafir) → token
2. `GET /availability?hotelId=1&checkInDate=...&checkOutDate=...&partySize=2` → oda tipi ve `roomAmount`
3. `POST /reservations` `{"roomTypeId":1,"checkInDate":"...","checkOutDate":"...","partySize":2}` → `id`, `holdExpiresAt`, `roomAmount`
4. `POST /reservations/{id}/demo-payment` `{"idempotencyKey":"<uuid>","parts":[{"methodCode":"CARD","amount":"<roomAmount>"}]}` → CONFIRMED
5. `POST /reservations/{id}/cancel` `{"reason":"...","idempotencyKey":"<uuid>"}` → CANCELLED, girişe 24 saatten fazla varsa %50 iade

**Nasıl anlatırım:**
- Misafir başkası adına rezervasyon açabilir mi? Hayır. Gövdedeki `bookerGuestId` misafirde yok sayılır, token'daki misafir kullanılır. Procedure de `fn_actor_can_act` ile ayrıca kontrol eder.
- Başkasının rezervasyonuna neden 403 değil 404? İd'ler sıralı; 403 "böyle bir kayıt var" demek olurdu. 404 ile varlık bilgisi de sızmaz (IDOR önlemi).
- Bölünmüş ödeme procedure'e nasıl gidiyor? Tek `nvarchar(max)` JSON parametresiyle; procedure `OPENJSON ... WITH` ile tabloya çevirir. Tablo tipi parametre (TVP) sürücüye bağımlı kod gerektirirdi.
- Çift tıklamada iki kez para çekilir mi? Hayır. `UNIQUE(reservation_id, operation_type)` ikinci ROOM_PAYMENT'ı imkânsız kılar; procedure tekrar çağrıda ilk sonucu döner.
- Tutarı kim belirler? Sunucu. İstemcinin gönderdiği parçaların toplamı gece fiyatlarının toplamına eşit değilse 400 `PAYMENT_AMOUNT_MISMATCH`.
- Ödeme süresi dolarsa? Procedure 51002 fırlatır, API 410 `HOLD_EXPIRED` döner; frontend "süre doldu, yeniden ara" ekranını gösterir.

**Sıradaki ilk komut (Gün 11):** `./mvnw -B verify`, ardından resepsiyon uçları (check-in, ek hizmet, hesap, check-out, temizlik, günlük giriş/çıkış listesi, oda durumu) ve yönetici rapor uçları.

## Gün 11 — 13 Aralık 2026 (takvim 4 gün önde)

**Alp:** Resepsiyon uçları (`ReceptionController`, `ReceptionService`, `ReceptionRepository`, `ReceptionDtos`):
`GET /reception/events` (bugünün girişleri/çıkışları), `GET /reception/rooms` (oda panosu), `GET /reception/extra-services`, `POST /reception/reservations/{id}/check-in` (201), `POST /reception/reservations/{id}/no-show`, `POST /reception/stays/{id}/services` (201), `POST /reception/stay-services/{id}/void`, `GET /reception/stays/{id}/bill`, `POST /reception/stays/{id}/check-out`. Ödeme parçası JSON'u `PaymentPartsJson`'a taşındı (ödeme ve check-out ortak).

**Efe:** Yönetici raporları (`AdminReportController`: `GET /admin/reports/period`, `GET /admin/reports/monthly`), `ProcedureExecutor.queryProcedureSets` (çoklu sonuç kümesi), temizlik işleri (`CleaningController`: `GET /reception/cleaning-tasks`, `GET /reception/housekeepers`, `POST /reception/cleaning-tasks/{id}/start`, `/complete`), konaklayan kişiler (`PUT /reservations/{id}/occupants`).

**Testler:** Backend 84 test (23 yeni).

**Resepsiyon akışı (Postman / frontend):**
1. `GET /reception/events` → bugünkü girişlerden rezervasyon seç
2. `PUT /reservations/{id}/occupants` → kimlik bilgileri
3. `POST /reception/reservations/{id}/check-in` → `stayId`, oda OCCUPIED
4. `POST /reception/stays/{stayId}/services` `{"extraServiceId":3,"quantity":2}`
5. `GET /reception/stays/{stayId}/bill` → `balanceAmount`
6. `POST /reception/stays/{stayId}/check-out` `{"lateCheckout":false,"idempotencyKey":"<uuid>","parts":[{"methodCode":"CARD","amount":"<balance>"}]}` → COMPLETED, oda CLEANING
7. `GET /reception/cleaning-tasks` → `POST .../start` `{"assignedStaffId":..,"version":".."}` → `POST .../complete` → oda AVAILABLE

**Nasıl anlatırım:**
- Resepsiyon başka otelin odalarını görebilir mi? Hayır. Resepsiyon her zaman kendi otelinde çalışır; başka otel isterse 403, başka otelin konaklamasına 404. Yönetici hangi oteli istediğini `hotelId` ile söyler.
- Hesaptaki bakiye ile check-out'un beklediği tutar nasıl hep aynı? İkisi de `fn_stay_bill` fonksiyonundan geliyor; Java toplamı kendisi hesaplamıyor.
- Raporun üç parçası tek çağrıda nasıl geliyor? `usp_report_period` üç SELECT döndürüyor; JDBC'de `getMoreResults()` ile sırayla okunuyor.
- İki resepsiyonist aynı temizlik işini aynı anda güncellerse? `row_version` (rowversion) ile iyimser kilitleme: UPDATE `WHERE row_version = ?` ile yapılır, ikinci kişi 409 VERSION_CONFLICT alır.
- Temizlik işi neden elle açılmıyor? Check-out trigger'ı açıyor; bir odada aynı anda tek açık iş olabilir (filtreli unique indeks).
- Konaklayan kişi eklerken aynı kişi iki kez kaydedilir mi? Hayır. Kimlik belgesi (tip + ülke + numara) tekil; varsa mevcut misafir kaydı kullanılıyor.

**Sıradaki ilk komut (Gün 12):** `./mvnw -B verify`, ardından frontend iskeleti (React + Vite), giriş ekranı ve otel/müsaitlik sayfaları.

## Gün 12 — 13 Aralık 2026 (takvim 5 gün önde; backend tamamlandı)

**Alp:** Yönetici katalog yönetimi (`AdminCatalogController`: otel, oda tipi, oda, sezon fiyatı, ek hizmet; listele/ekle/güncelle, oda bakım aç/kapa), `GET /reception/reservations` (kod, durum, giriş tarihi filtreli arama), `ReservationExpiryJob` (dakikada bir `usp_expire_reservations`, audit kaynağı JOB), `ProcedureExecutor`'da kaynak parametresi (API/JOB).

**Efe:** Personel yönetimi ve personel giriş hesabı açma (`AdminStaffController`: `/admin/staff`, `/admin/staff/{id}/account`), işlem geçmişi (`GET /admin/audit-logs`), otomatik deploy iş akışı (`.github/workflows/deploy.yml`, Mac'teki self-hosted runner), `docs/deploy.md` "Otomatik deploy" bölümü.

**Testler:** Backend 105 test (21 yeni).

**Nasıl anlatırım:**
- İki yönetici aynı oteli aynı anda düzenlerse? Her kayıtta `row_version` var. Form açılırken okunan sürüm PUT'ta geri gelir; UPDATE `WHERE id = ? AND row_version = ?` ile yapılır. Arada başkası kaydettiyse 0 satır güncellenir ve 409 VERSION_CONFLICT döner (iyimser kilitleme).
- Neden silme yok? Geçmiş rezervasyonlar ve raporlar otel/oda/fiyat kayıtlarına bağlı. Silmek FK'ye takılır ve geçmişi bozar; `isActive=false` ile satıştan kaldırılır.
- Fiyat değişince eski rezervasyonun tutarı değişir mi? Hayır. Rezervasyon anındaki gece fiyatı `reservation_nights`'a, hizmet fiyatı `stay_services`'e kopyalanır (snapshot).
- Ödenmeyen rezervasyon ne olur? 30 dakika sonra `ReservationExpiryJob` onu EXPIRED yapar, trigger gece kilitlerini siler, oda tekrar satılır. Audit'te kaynak "JOB" görünür.
- Personel hesabı ile personel kaydı farkı? `staff` çalışan bilgisi, `users` giriş hesabı. Kat görevlisinin hesabı yok. Personel pasifleşince hesabı da giriş yapamaz.
- İşlem geçmişine kim yazar? Yalnızca trigger'lar. Uygulamanın audit tablosuna yazma/silme yolu yok.

**Sıradaki ilk komut (Gün 13):** `cd frontend && npm ci && npm run dev` (frontend iskeleti 13. günde kurulacak).

## Gün 13 — 13 Aralık 2026 (takvim 5 gün önde; frontend başladı)

**Alp:** Frontend altyapısı (`frontend/`): React 19 + Vite 8 + TypeScript 7 (strict) + React Router 8, Node 24. Tek HTTP kapısı `api/client.ts` (Bearer token, tipli `ApiError`, 401'de oturumu kapatma), backend DTO'larının tipleri (`api/types.ts`), `useApi` kancası (yükleniyor / hata / başarılı), oturum (`auth/AuthProvider.tsx`: sessionStorage + `/auth/me` doğrulaması + süre dolunca çıkış), rol korumalı yönlendirme (`RequireRole`), ortak bileşenler, tasarım belirteçleri, CI'da `frontend` işi.

**Efe:** Herkese açık sayfalar: ana sayfa (otel listesi), otel ayrıntısı (olanaklar, oda tipleri), müsaitlik arama (değerler adres çubuğunda, gece gece fiyat dökümü), giriş ve misafir kayıt formları. `docs/deploy.md` 7. adım: Cloudflare Pages ayarları.

**Kontrol:** `npm run build` (tsc -b + vite build) temiz. Sayfalar tarayıcıda sahte API yanıtlarıyla denendi (yalnız yerel kontrol; uygulamada sahte veri yok): liste, ayrıntı, arama sonucu, `/account` → `/login?next=` yönlendirmesi, 401 mesajı, kayıt formu alan hataları, 404, telefon genişliği.

**Yerelde çalıştırma:** backend `localhost:8080`'de açıkken `cd frontend && npm ci && npm run dev` → `http://localhost:5173`. Vite `/api` isteklerini backend'e iletir; CORS gerekmez.

**Nasıl anlatırım:**
- Token nerede saklanıyor, neden? `sessionStorage`: sekme kapanınca silinir, ortak bilgisayarda oturum kalmaz. Bitiş zamanı da saklanır; süresi geçmiş token gönderilmez, süre dolunca otomatik çıkış yapılır.
- Biri tarayıcıda `RequireRole`'ü atlatırsa? Sadece ekranı görür, veri göremez. Asıl kontrol backend'de: `SecurityConfig` her istekte JWT'deki rolü yeniden denetler, 403 döner.
- Para neden string? `DECIMAL(12,2)` değeri JavaScript number'a çevrilirse 0,1 + 0,2 gibi yuvarlama hataları olur. Ekran tutarı hiç hesaplamaz, yalnız metni "1.250,00 ₺" biçimine sokar (`api/format.ts`).
- Müsaitlik formundaki kontroller neden iki yerde? Ekrandaki kontrol kullanıcıya anında mesaj vermek için; asıl kural `usp_find_available_rooms` içinde (geçmiş tarih yok, en fazla 30 gece). Ekran atlatılsa bile prosedür THROW eder.
- Kullanıcı istek sürerken başka otele geçerse? `useApi` eski isteği `AbortController` ile iptal eder; geç gelen eski yanıt yeni sayfanın verisini ezmez.
- Girişte "e-posta mı yanlış parola mı" neden söylenmiyor? Hangi e-postaların kayıtlı olduğu dışarıdan öğrenilemesin diye.
- `?next=` ile açık yönlendirme olur mu? Hayır. Yalnız `/` ile başlayan site içi yollar kabul edilir; `//site.com` reddedilir (`safeNextPath`).
- Sayfa yenilenince Cloudflare neden 404 vermiyor? Pages, projede `404.html` olmadığı için bilinmeyen her yola `index.html`'i veriyor (SPA davranışı; eski `_redirects` kuralı 17 Aralık'ta kaldırıldı); hangi sayfanın açılacağına React Router karar veriyor.

**Sıradaki ilk komut (Gün 14):** `cd frontend && npm ci && npm run build`, ardından misafir rezervasyon/ödeme/rezervasyonlarım ekranları (Alp) ve resepsiyon ekranları (Efe).

## Gün 14 — 14 Aralık 2026 (takvim 5 gün önde)

**Alp:** Misafir rezervasyon akışı. Müsaitlik sonucunda "Rezervasyon yap" (`POST /reservations`, oda 30 dk ayrılır), Rezervasyonlarım (`/me/reservations`, ACTIVE/PAST/ALL + sayfalama), rezervasyon ayrıntısı (`/me/reservations/:id`): sunucu saatine göre geri sayım, bölünmüş demo ödeme (en fazla 5 parça), iptal (gerekçe + iade kuralı açıklaması), konaklayan kişiler formu. Ortak bileşenler: `PaymentPartsEditor`, `Pagination`, `Countdown`. Giriş sonrası role göre yönlendirme (`homePathFor`).

**Efe:** Resepsiyon ekranları (`/reception`): Bugün (gelecekler/çıkacaklar), rezervasyon arama, rezervasyon işlem sayfası (check-in, gelmedi), konaklama paneli (hesap, ek hizmet ekle/iptal, geç çıkış seçenekli check-out), oda panosu, temizlik işleri (başlat/tamamla, 409 uyarısı). Yönetici aynı ekranları otel seçerek kullanır. Backend'e `GET /reception/reservations/{id}/stay` eklendi (ekranın stayId bulması için).

**Testler:** Backend 107 test (2 yeni). Frontend `npm run build` temiz; misafir ödeme ve resepsiyon check-out akışları tarayıcıda sahte API yanıtlarıyla denendi (gönderilen JSON gövdeleri kontrol edildi).

**Nasıl anlatırım:**
- Geri sayım neden sunucu saatine göre? Kullanıcının bilgisayar saati yanlış olabilir. Yanıttaki `serverTime` ile fark bir kez ölçülür. Asıl karar yine sunucuda: süresi geçmiş ödeme 51002 ile reddedilir, job rezervasyonu EXPIRED yapar.
- Bölünmüş ödemede toplam nasıl kontrol ediliyor? Ekran tutarları kuruş tam sayısına çevirip topluyor (float yok). Asıl kontrol `usp_pay_reservation` içinde: toplam oda bedeline eşit değilse 51004.
- Ödeme düğmesine iki kez basılırsa? Düğme istek sürerken kilitli. Ayrıca aynı parçalarla tekrar denemede aynı idempotency anahtarı gider; backend ikinci tahsilat yapmaz.
- Check-out'ta geç çıkış ücretini kim hesaplıyor? `usp_check_out` (son gece × 2). Ekran aynı formülle sadece "tahsil edilecek" tutarı önceden gösteriyor ki ödeme parçaları doğru girilsin.
- İki resepsiyonist aynı temizlik işini başlatırsa? İkincisi 409 VERSION_CONFLICT alır (row_version); ekran "başkası güncelledi, yenileyin" der.
- Hizmet iptalinde satır neden silinmiyor? Denetim izi: satır VOID olur, gerekçe saklanır, toplamdan düşer.
- Resepsiyonist başka otelin ekranını açabilir mi? Hayır. Otel token'dan gelir; başka otel istenirse 403, başka otelin rezervasyonu 404.

**Sıradaki ilk komut (Gün 15):** `cd frontend && npm ci && npm run build`, ardından yönetici paneli (katalog, personel, raporlar + grafikler, işlem geçmişi).

## Gün 15 — 15 Aralık 2026 (takvim 5 gün önde; ekranlar tamamlandı)

**Alp:** Yönetici paneli (`/admin`, yalnız ADMIN; yönetici girişte buraya gelir). Raporlar: otel / dönem / yıl filtreleri (adres çubuğunda), dönem özeti kartları (doluluk, net tahsilat, konaklama geliri, rezervasyon-iptal-gelmedi), oda tipine göre tahsilat ve en çok satan hizmetler tabloları, Recharts ile aylık doluluk (çizgi) ve net tahsilat (çubuk) grafikleri + tablo görünümü. Raporlar sayfası ayrı JS dosyasına bölündü (lazy).

**Efe:** Katalog yönetimi (`/admin/catalog`: otel bilgisi, oda tipleri + sezon fiyatları, odalar + bakım aç/kapa, ek hizmetler; ekle/düzenle, pasifleştirme, 409 uyarısı), personel yönetimi ve giriş hesabı açma (`/admin/staff`), işlem geçmişi (`/admin/audit`, önce/sonra JSON). Ortak `RecordForm` bileşeni ve `useRecordEditor` kancası.

**Kontrol:** `npm run build` temiz. Raporlar, katalogda 409 çakışma mesajı, personel listesi ve işlem geçmişi tarayıcıda sahte API yanıtlarıyla denendi.

**Nasıl anlatırım:**
- Grafikler neden iki ayrı grafik, tek grafikte iki eksen değil? Yüzde (0–100) ve TL (yüz binler) farklı ölçek; çift eksenli grafik iki çizginin kesişmesini anlamlıymış gibi gösterip yanıltır.
- Net tahsilat ile konaklama geliri neden farklı? Biri paranın kasaya girdiği gün (ön ödeme, iade), diğeri check-out olduğu döneme yazılır (V009 açıklaması).
- Grafikte para neden number'a çevriliyor, bu "para string" kuralını bozmuyor mu? Yalnız çizim (piksel yüksekliği) için. Tooltip ve tablo backend'in orijinal metnini gösterir; ekranda hiçbir tutar hesaplanmaz.
- İki yönetici aynı oda tipini aynı anda düzenlerse? İkincisi 409 VERSION_CONFLICT alır; form "başkası değiştirdi, yenileyin" der (row_version ile iyimser kilit).
- Odayı neden her durumda bakıma alamıyorum? Dolu veya temizlikteki odanın durumu trigger'ların; yönetici yalnız boş ↔ bakım geçişini yapar.
- Personele rol neden seçilmiyor? Rol görevden türetilir (resepsiyon → RECEPTION, müdür → ADMIN); kat görevlisine hesap açılmaz. Formdan yetki yükseltilemez.
- İşlem geçmişini kim yazıyor, silinebilir mi? Yalnız `tr_reservations_audit` ve `tr_payments_audit` trigger'ları yazar; uygulamada yazma/silme yolu yok.

**Sıradaki ilk komut (Gün 16):** `cd backend && ./mvnw -B verify` ve `cd frontend && npm run build`; ardından uçtan uca test senaryoları ve rapor hazırlığı (roadmap Gün 16–18).

## Gün 16 — 15 Aralık 2026 (takvim 6 gün önde; test ve savunma hazırlığı)

**Alp:** Rezervasyon onay e-postası. Ödeme prosedürü e-postayı zaten kuyruğa yazıyordu (`email_outbox`, V006). Şimdi `EmailOutboxJob` dakikada bir kuyruğu işler: satırı atomik olarak sahiplenir (`UPDATE TOP ... OUTPUT` + `READPAST`), Gmail SMTP ile Türkçe düz metin e-posta gönderir, başarılıysa SENT, hata olursa 5 ve 10 dk sonra yeniden dener, 3. hatada FAILED. `MAIL_ENABLED=true` olmadan çalışmaz. Yeni SQL testi `13_email_outbox.sql`. Hocanın SA parolası uyarısı için arşivdeki eski compose dosyası ve CI'daki sabit parola temizlendi.

**Efe:** Postman koleksiyonu (`postman/`, 32 istek, 4 klasör): 401/403 ve üç tür JWT kurcalama, 409 çakışma, ödeme ve check-out ROLLBACK kanıtları. Koleksiyon yorumlu `build_collection.py` betiğinden üretilir. CI'a `api` işi eklendi: gerçek SQL Server + gerçek backend jar'ı + newman. `docs/test-report.md` ve hocanın issue #23 sorularına cevaplar: `docs/savunma-notlari.md`.

**Kontrol:** `./mvnw verify` 114 test geçti. Koleksiyondaki 38 betik `node --check` ile denetlendi. SQL ve API testleri CI'da.

**Uçtan uca testin yakaladığı hatalar (düzeltildi):**
- Turkish_CI_AS'ta `LOWER('IST')` noktasız ı ile "ıst" verir. Demo misafir e-postası "misafirıst1@..." olmuştu, demo misafir hesabı açılamıyordu. Küçültme artık `COLLATE Latin1_General_100_CI_AS` ile.
- Seed sabah çalışınca bugünkü girişlerin check-in saati (14.00) gelecekte kalıyordu. Check-out anı check-in'den önce düşüp `CK_stays_checkout_after_checkin`'e takılıyordu (500). Gelecek zamanlar artık "şimdi"den biraz öncesine çekiliyor; çıkış < temizlik < aynı odaya giriş sırası korunuyor.
- Ayrıca var olmayan bir adrese istek 500 dönüyordu; artık 404 `NOT_FOUND` (yanlış HTTP yöntemi 405). `GlobalExceptionHandler`.
- Anlatım: birim testleri veritabanını taklit ettiği için bu hataları göremezdi; gerçek SQL Server + gerçek backend üzerinde koşan Postman testi yakaladı.

**Nasıl anlatırım:**
- E-posta neden ödemeyle aynı anda gönderilmiyor? Outbox deseni: ödeme transaction'ı yalnız kuyruğa yazar. Gmail çökse de onay geri alınmaz. Ödeme geri alınırsa kuyruk satırı da hiç oluşmaz.
- İki backend aynı e-postayı iki kez gönderebilir mi? Hayır: sahiplenme tek cümle, `READPAST` başka işin kilitlediği satırı atlar.
- Backend gönderim sırasında kapanırsa? Satır PROCESSING'de kalır. 10 dk sonra "takılmış" sayılıp yeniden alınır.
- Süre dolumu ve no-show neden farklı tetikleniyor? `docs/savunma-notlari.md` bölüm 3.
- JWT kurcalama nasıl gösterilir? `docs/savunma-notlari.md` bölüm 5 (Postman 02 klasörü).

**Sıradaki ilk komut (Gün 17):** README ve kurulum dokümanını güncelle, final ER diyagramı, `docs/` altında final rapor ve video senaryosu (roadmap Gün 17).

## Gün 17 — 16 Aralık 2026 (takvim 6 gün önde; belgeler ve rapor)

**Alp:** README baştan yazıldı (ödev gereksinimi -> karşılığı -> kanıt tablosu). Yeni `docs/setup.md` (sıfırdan geliştirme kurulumu). ER diyagramı görsel olarak `docs/images/er-diagram.png/.svg`. `migrate.py`'ye üç komut: `app-user` (az yetkili `otel_app`, eskiden elle SQL), `backup` (sıkıştırılmış tam yedek), `bundle` (tek dosyalık teslim betiği `database/anadolu_hotels_tam_kurulum.sql`). `docs/deploy.md`'ye "Canlıda uçtan uca kontrol" ve yedekten dönüş. Hesap ekranı artık `usp_calculate_stay_total` procedure'ünü çağırıyor (ödevin zorunlu 2. procedure'ü API'den kullanılmıyordu). Kök `.env.example`'daki yanlış `VITE_API_BASE_URL` kaldırıldı.

**CI:** `database` işi tek dosyalık betiği boş bir veritabanına kurup yedek komutunu da deniyor. `api` işi backend'i artık `sa` değil `otel_app` ile başlatıyor; Postman senaryolarının geçmesi en az yetkinin yettiğini kanıtlıyor.

**Efe:** `docs/final-rapor.md` ve `docs/video-senaryosu.md` (video yayımlandıktan sonra kaldırıldı).

**Nasıl anlatırım:**
- Neden migration dosyaları ve bir de tek dosya? Geliştirmede sıralı ve tekrar çalıştırılabilir migration'lar; teslimde değerlendirici Python kurmadan tek dosyayla kurabilsin. İkisi aynı içerik; CI farklılaşırsa kırmızı olur.
- Backend neden `sa` ile bağlanmıyor? En az yetki: SQL injection olsa bile tablo silemez, şema değiştiremez. Trigger ve procedure'ler dbo sahipliğinde çalıştığı için ek yetki gerekmez (ownership chaining).
- Konaklama toplamı nerede hesaplanıyor? `fn_stay_bill` (oda geceleri + aktif hizmetler + ek ücretler - ödenen). `usp_calculate_stay_total` yetkiyi kontrol edip bunu döndürür, check-out da aynı fonksiyonla karar verir.

**Sıradaki ilk komut (Gün 18):** son düzeltmeler, teslim kontrol listesi, video ve canlı site linki README'ye, `v1.0` etiketi.

## Gün 18 — 17 Aralık 2026 (teslim kontrolü)

**Alp:** Ödev PDF'i madde madde `docs/teslim-kontrol-listesi.md`'de işaretlendi. İki eksik bulunup kapatıldı:
1. **DELETE yoktu.** PDF REST için GET/POST/PUT/DELETE ve yönetici için "silebilecek" diyor. Oda tipi, oda, sezon fiyatı, ek hizmet ve personel için `DELETE ...?version=` eklendi (`AdminCatalogRepository.delete`, `StaffService.delete`). Yönetici ekranlarında iki adımlı "Sil" düğmesi (`components/DeleteButton.tsx`). Postman'a 05 klasörü.
2. **Entity katmanı yoktu.** `backend/.../entity/` altında 14 JPA entity (13 ödev tablosu + otel), `@Immutable`, açılışta `ddl-auto: validate`. `EntityMappingTest` eşlemeyi veritabanısız denetler.

**CI'ın yakaladığı hata:** Postman 05 ilk koşuda yönetici "yeni sezon fiyatı" isteğinde 500 aldı. Sebep: `rooms` ve `season_prices` tablolarında trigger var ve SQL Server trigger'lı tabloda `INSERT ... OUTPUT INSERTED.id` cümlesini `INTO` olmadan kabul etmez (hata 334). Yani ekrandan yeni oda ve yeni sezon eklemek baştan beri bozuktu; birim testler veritabanını taklit ettiği için göremedi. `AdminCatalogRepository.insert` artık id'yi `OUTPUT ... INTO @ids` ile tablo değişkenine yazıp okuyor. Postman'a oda ekle/sil adımları da eklendi.

**Nasıl anlatırım:**
- Silince geçmiş bozulmaz mı? Bozulmaz, çünkü karar veritabanında. Kullanılmış oda tipinin odası, odanın rezervasyonu, sezonun satılmış gecesi (`reservation_nights.season_price_id`), hizmetin konaklama satırı, personelin hesabı veya check-in kaydı varsa FK (`NO ACTION`) DELETE'i 547 hatasıyla reddeder. API bunu 409 IN_USE'a çevirir. Yalnız hiç kullanılmamış (yanlış girilmiş) kayıt silinir.
- Neden otel silinmiyor? Tüm kataloğun kökü; tek bir yanlış tık her şeyi kilitlerdi. Pasifleştirme yeterli.
- Silmede neden version? Düzenlemedeki iyimser kilidin aynısı: ekranda eski hâlini gördüğün kaydı silemezsin, arada değiştiyse 409 VERSION_CONFLICT.
- Entity'ler neden salt okunur? Yazma ORM'den yapılsaydı procedure'deki kurallar (çakışma, tutar kontrolü, yetki) atlanabilirdi. Ödev de "yalnız ORM ile tablo okumak yeterli değil" diyor. Entity'ler tablo modelini ve ilişkileri gösterir, şemayla uyumu her açılışta denetlenir.
- `ddl-auto: validate` ne yapar? Tablo oluşturmaz; her entity'nin tablosu, sütunu ve sütun türü veritabanında var mı diye bakar, yoksa uygulama başlamaz. CI'da `api` işi backend'i gerçek SQL Server'a karşı açtığı için her PR'da kanıtlanır.

