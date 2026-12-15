# Kararlar

`docs/project-contract.md` ile çelişen her karar buraya tarihli olarak yazılır. Bir karar SQL, Java ve frontend'i etkiliyorsa üçü aynı PR'da uyarlanır.

| Tarih | Karar | Gerekçe | Etkilediği katmanlar |
| --- | --- | --- | --- |
| 2026-12-07 | Takvim 12 oturumdan 18 güne çıkarıldı: her gün bir Alp, bir Efe commit'i (`docs/roadmap-18-gun.md`). Teslim 25 Aralık. | Eski takvim (7 Kasım–1 Aralık) geçti. | Tümü |
| 2026-12-07 | Kapsamdan çıkarılanlar (P2, zaman kalırsa): `reviews`, `hotel_images` yükleme, olanak yönetim ekranı. `amenities` yalnızca seed ile. | 18 günde zorunlu çekirdek önce gelir; bunlar puan getirmiyor. | DB, API, frontend |
| 2026-12-07 | Ödemede `idempotency_key` + `request_hash` yerine `UNIQUE(reservation_id, operation_type)` yeterli. `sp_getapplock` kullanılmaz. | Çift satışı `room_night_locks` PK'si zaten engelliyor; ek karmaşıklık gereksiz. | DB, API |
| 2026-12-07 | `migrate.py` checksum'sız, sıralı ve idempotent (uygulanan sürüm `schema_migrations`'ta). `security.sql` isteğe bağlı. | Basitlik. | DB, scripts |
| 2026-12-07 | Çakışma trigger'ı okunur hata verir: `THROW 51001, 'Oda bu tarihlerde dolu'`. PK yalnızca eşzamanlılık güvencesi. | Videoda hatanın trigger'dan geldiği açıkça görünmeli. | DB, API hata eşlemesi |
| 2026-12-07 | `usp_check_out` yalnızca test veritabanında etkin `@SimulateFailure` parametresi alır (ödeme satırından sonra hata). | ROLLBACK'i videoda önce/sonra sorgusuyla göstermek için. | DB, test |
| 2026-12-07 | Spring Boot 4.1.3 (4.1.x son yama), springdoc 3.2.1. | Sözleşmedeki 4.1.2'nin yaması; Initializr yerine Maven Central'dan doğrulandı. | Backend |
| 2026-12-07 | Canlı ortam: backend + SQL Server Alp'in Mac'inde Docker, Cloudflare Tunnel ile `api.otel.<alan-adı>`; frontend Cloudflare Pages ile `otel.<alan-adı>`. Yedek: Azure SQL ücretsiz katman. | Ekip kararı. Cloudflare SQL Server barındırmaz. | Deploy |
| 2026-12-07 | SQL testleri her PR'da GitHub Actions'ta SQL Server 2022 servis konteynerinde koşar. | Kişisel makineye bağımlı olmadan trigger/prosedürleri gerçek motorla doğrulamak. | CI, DB |
| 2026-12-07 | Önceki çalışmalar (`backend/`, `database/`, eski README) `archive/eski-calismalar/` altına taşındı. | Yeni yapıyla karışmasın, geçmiş kaybolmasın. | Depo |
| 2026-12-09 | Her kod dosyasında ayrıntılı Türkçe yorum zorunlu: ne yapar, neden böyle yazıldı, hangi tablo/trigger/endpoint/ekranla bağlantılı. | Hocanın sözlü soru-cevabına hazırlık; iki üye de her satırı açıklayabilmeli. | Tümü |
| 2026-12-09 | Uygulanmış `V001__catalog.sql`'e yalnızca yorum eklendi, DDL değişmedi. | `migrate.py` checksum tutmuyor; yorum değişikliği mevcut veritabanlarını etkilemez. Şema değişikliği her zaman yeni migration ile yapılır. | DB |
| 2026-12-09 | Katalog seed'i: 4 otel × 3 oda tipi × 20 oda, fiyat katsayıları İST 1.60 / ANK 1.20 / SİV 1.00 / ÇNK 0.90; yaz ×1.40, yılbaşı ×1.60. | Fiyat farkı ve sezon etkisi sunumda sorgularla gösterilebilsin. | DB, demo |
| 2026-12-09 | 4. günün trigger'ları iki migration'a bölündü: `V003__reservation_inventory.sql` (Alp) ve `V004__audit_and_validation.sql` (Efe). Prosedürler 5. günde `V005` ile gelir; sözleşmedeki V003/V004 dosya adları buna göre kaydı. | Her üyenin commit'i kendi migration dosyası olsun, sunumda kimin neyi yazdığı net görünsün. | DB |
| 2026-12-09 | Yeni rezervasyon yalnızca PENDING doğar; izinli geçişler PENDING→CONFIRMED/CANCELLED/EXPIRED, CONFIRMED→CHECKED_IN/CANCELLED/NO_SHOW, CHECKED_IN→COMPLETED (51003). Kilit tutan durumlar: PENDING, CONFIRMED, CHECKED_IN, COMPLETED. | Geri dönüşsüz durumlar ödeme ve kilit verisiyle çelişmesin. 6. gündeki örnek veri üreticisi de bu sırayla UPDATE eder. | DB, API, seed |
| 2026-12-09 | Audit trigger'ları kullanıcıyı `SESSION_CONTEXT('actor_user_id')`, kanalı `SESSION_CONTEXT('source')` ile alır; backend her istekte `sp_set_session_context` çağırır. | Uygulama tek veritabanı kullanıcısıyla bağlanır; trigger gerçek kullanıcıyı başka yoldan bilemez. | DB, API |
| 2026-12-09 | Ödeme satırı değiştirilemez; yalnızca `stay_id` NULL'dan bir değere geçebilir. İade toplamı tahsilatı aşamaz (51004). | Muhasebe izi; düzeltme iade satırıyla yapılır. | DB, API |
| 2026-12-10 | 5. günün prosedürleri iki migration: `V005__availability_and_hold.sql` (Alp), `V006__payment_cancel_expire.sql` (Efe). | Her üyenin commit'i kendi dosyası. | DB |
| 2026-12-10 | Ödeme idempotentliği `IdempotencyKey`/`RequestHash` parametresi olmadan: CONFIRMED + mevcut ROOM_PAYMENT işlemi varsa yeni tahsilat yapılmadan sonuç döner. İptalde de aynısı. | 7 Aralık kararıyla uyumlu (UNIQUE işlem türü yeterli). | DB, API |
| 2026-12-10 | "Bugün" ve 14.00 giriş saati `fn_istanbul_now()` = `DATEADD(hour, 3, SYSUTCDATETIME())` ile. | Türkiye sabit UTC+3; Linux'taki SQL Server'da saat dilimi adına bağımlı olmamak için. | DB |
| 2026-12-10 | Ödeme şimdilik konaklayan kişi listesini şart koşmuyor; `usp_set_reservation_guests` 11. günde. | 5. günü ödeme/iptal çekirdeğine odaklamak. | DB, API |
| 2026-12-10 | `cancellation_reason` hem iptal hem gelmedi (NO_SHOW) gerekçesi için kullanılır. | Ayrı sütun gereksiz; durum zaten hangisi olduğunu söylüyor. | DB |
| 2026-12-10 | Demo verisi `seed/002_demo_data.sql`: 800 rezervasyon, bugüne göreli tarihler, formülle (deterministik) üretim; tablolara doğrudan yazılır ama trigger'lar açık kalır. Giriş yapamayan `sistem@anadoluhotels.local` (ADMIN, is_active=0) oluşturan kullanıcıdır. | Hold procedure'ü geçmiş tarihe izin vermez; geçmiş veri yine de iş kurallarından geçmeli. | DB, demo, raporlar |
| 2026-12-10 | Canlı ortam `docker-compose.yml` ile: SQL Server `platform: linux/amd64` (Rosetta), portlar yalnızca 127.0.0.1, cloudflared token'lı (uzaktan yönetilen) tunnel ve `tunnel` profili. | Mac'te tek komutla kurulum; veritabanı dışarı kapalı; yerelde token'sız çalışma. | Deploy |
| 2026-12-10 | `otel_app` kullanıcısı şimdilik `docs/deploy.md`'deki elle komutla oluşturulur; 12. günde betiğe taşınacak. | Kullanıcının şifresi yalnızca Mac'teki `.env`'de. | Deploy, DB |
| 2026-12-11 | 7. gün iki migration: `V007__check_in_and_services.sql` (Alp), `V008__check_out.sql` (Efe). | Her üyenin commit'i kendi dosyası. | DB |
| 2026-12-11 | Oda durumunun (OCCUPIED / CLEANING / AVAILABLE) tek sahibi trigger'lar: `tr_stays_room_status` ve `tr_cleaning_tasks_room_status`. Procedure'ler ve backend oda durumunu doğrudan yazmaz (bakım hariç). | Kural tek yerde; elle yapılan SQL de aynı sonucu verir. | DB, API |
| 2026-12-11 | Erken check-out'ta bugünden sonraki gecelerin kilitlerini `usp_check_out` siler; iade yapılmaz. | COMPLETED son durum, V003 trigger'ı bir daha kilit yazmaz; oda yeniden satılabilir. | DB |
| 2026-12-11 | Rollback kanıt testi gerçek (COMMIT edilmiş) veri + geçici hata trigger'ı + önce/sonra temizleme ile yapılır. | Procedure'ün ROLLBACK'i dış transaction'ı da geri aldığı için dış transaction içinde karşılaştırma yapılamaz. | Test |
| 2026-12-11 | Temizlik işinin `created_at` değeri check-out zamanıdır. | Temizlik süresi raporu (8. gün) çıkış anından ölçülsün. | DB, raporlar |
| 2026-12-11 | Demo verisinde konaklamalar tur tur (k = 0..9) yazılır: giriş → hizmet → çıkış → temizlik DONE. | Trigger'lar dolu odaya girişi engellediği için aynı odanın konaklamaları kronolojik sırayla işlenmeli. | DB, demo |
| 2026-12-11 | 8. gün iki migration: `V009__reporting_views.sql` (Alp), `V010__performance_indexes.sql` (Efe). | Her üyenin commit'i kendi dosyası. | DB |
| 2026-12-11 | Raporlar inline TVF (`fn_report_*`) + yetkili procedure; aylık rapor dönem fonksiyonunu ay ay çağırır. | Tek formül; JOIN'lenebilir; parametreli. | DB, API |
| 2026-12-11 | Raporları yalnızca aktif ADMIN görür (`fn_is_report_admin`); resepsiyon 51007. | Sözleşme yetki tablosu. | DB, API |
| 2026-12-11 | Rapor tarih filtreleri sütuna değil sabite uygulanır (yerel gün → UTC). | Sargable; indeks kullanılabilsin. | DB |
| 2026-12-11 | İndeks ölçümü ayrı `AnadoluHotelsBenchmark` DB'sinde, `reservations` ile aynı tipte 60.000 satırlık tabloda; her PR'da CI'da yeniden çalışır, okuma azalmazsa kırmızı. | Asıl DB'nin doğruluk indeksleri düşürülmez; trigger'lar ölçümü bozmaz. | DB, rapor |
| 2026-12-12 | Kimlik doğrulama Spring Security OAuth2 Resource Server + Nimbus (HS256); JJWT yok. Token claim'leri yalnızca `sub` (users.id), `role`, `iss`, `iat`, `exp`. | Sözleşme; JWT şifreli değil. | API |
| 2026-12-12 | Her istekte kullanıcı DB'den okunur (aktiflik); otel kapsamı token'da değil DB'de. | Pasifleştirme anında etkili olsun. | API |
| 2026-12-12 | Demo hesapları SQL seed yerine `DemoAccountInitializer` (`demo` profili, `DEMO_PASSWORD`) ile; admin için boş genel müdür personeli yoksa "Demo Yönetici" personeli eklenir. | Parola/hash repoya girmesin; `sistem@` hesabı mevcut genel müdüre bağlı (UX_users_staff). | API, demo |
| 2026-12-12 | Procedure çağrıları yalnızca `ProcedureExecutor` üzerinden; SESSION_CONTEXT set → çağrı → finally clear aynı bağlantıda. Adlar regex ile doğrulanır, değerler `?` ile bağlanır. | Audit doğruluğu, havuzda sızıntı yok, SQL injection yok. | API, DB |
| 2026-12-12 | SQL hata eşlemesi: 51001→409, 51002→410, 51003→409, 51004/51005/51010→400, 51007→403, 51006/51008/51009→409, 2601/2627→409 DUPLICATE, 1205→409 CONCURRENCY_CONFLICT; diğerleri 500. | Sözleşme bölüm 9.1. | API |
| 2026-12-12 | Backend testleri veritabanısız: birim + `@WebMvcTest` (Boot 4: spring-boot-starter-webmvc-test, -security-test). | CI backend işi SQL Server beklemesin; SQL doğruluğu database işinde. | Test |
| 2026-12-12 | Rezervasyon okumalarında (GET) yetki Java'da `ReservationService.canAccess` ile, yazmalarda procedure içinde `fn_actor_can_act` ile; iki kural aynı. Yetkisiz kişiye 404. | Düz SELECT'te procedure yok; varlık bilgisi sızmasın. | API |
| 2026-12-12 | Misafir rezervasyonunda `bookerGuestId` yok sayılır (token'daki misafir); personelde zorunlu. | Sözleşme 9.3. | API |
| 2026-12-12 | Procedure sonuçları OUTPUT parametresinden değil son SELECT'ten okunur (`ProcedureExecutor.queryProcedure`). | V005/V006 procedure'leri aynı değerleri SELECT ile de döndürüyor; tek çağırma biçimi. | API |
| 2026-12-12 | Ödeme parçaları procedure'e JSON metni olarak gider (`OPENJSON`), TVP kullanılmaz. | Sürücüye bağımlı kod yok; değer yine `?` ile bağlanır. | API, DB |
| 2026-12-12 | `idempotencyKey` istekte zorunlu ama şimdilik yalnızca log'a yazılır; çift işlem koruması `UNIQUE(reservation_id, operation_type)` ve procedure'ün tekrar çağrıda ilk sonucu dönmesi. Sözleşmedeki `idempotency_key`/`request_hash` sütunları V002'de yok. | Aynı rezervasyonda tek oda ödemesi / tek iptal kuralı bu kısıtla zaten garanti. | API, DB |
| 2026-12-12 | Misafir görünümünde `roomNumber` alanı JSON'a hiç yazılmaz (`@JsonInclude(NON_NULL)`); personel görür. | Sözleşme 9.3; oda bazlı doluluk bilgisi sızmasın. | API |
| 2026-12-12 | `GET /me/**` yalnız GUEST (URL kuralı, `SecurityConfig`). | Reddedilen istek aynı JSON 403 biçiminde dönsün. | API |
| 2026-12-13 | Resepsiyon otel kapsamı: RECEPTION kendi oteli (başka otel 403), ADMIN `hotelId` zorunlu (400). Kayıt düzeyinde (konaklama, hizmet, temizlik işi) başka otel 404. | Tek listede oteller karışmasın; IDOR önlemi. | API |
| 2026-12-13 | Hesap toplamları yalnız `fn_stay_bill`'den; Java satırları gösterir, toplamı yeniden hesaplamaz. | Ekran bakiyesi = check-out procedure'ünün beklediği bakiye. | API |
| 2026-12-13 | Check-out tekrarında ikinci tahsilat yok: konaklama kapalı olduğundan procedure 51003 → 409 INVALID_STATUS. | Ayrı idempotency tablosu gerekmez. | API |
| 2026-12-13 | Çoklu sonuç kümesi `ProcedureExecutor.queryProcedureSets` ile (rapor procedure'ü 3 SELECT). | Tek çağrı, tek transaction görüntüsü. | API |
| 2026-12-13 | Dönem raporunda `monthlySeries` yok; grafik `GET /admin/reports/monthly` ile ayrı çekilir. `topServices` id yerine `serviceCode` taşır. | `fn_report_top_services` kod döndürüyor; aylık seri zaten ayrı uçta. | API, frontend |
| 2026-12-13 | Temizlik işi durum geçişleri procedure değil `row_version` koşullu UPDATE; kurallar CHECK + V008 trigger'ında. 0 satırda sebep tekrar okunarak ayrılır (VERSION_CONFLICT / INVALID_STATUS). | Kural zaten veritabanında; iyimser kilitleme. | API, DB |
| 2026-12-13 | Konaklayanlar `@Transactional` + UPDLOCK ile Java'da; belgeyle bulunan misafir kaydı değiştirilmez, yoksa eklenir. Önce bütün liste doğrulanır, sonra yazılır. | Tek tablo, basit kural; başkasının misafir kaydı formdan düzenlenemesin. | API |
| 2026-12-13 | Katalog ve personel güncellemeleri `row_version` koşullu UPDATE (iyimser kilitleme); 0 satırda kayıt varsa 409 VERSION_CONFLICT, yoksa 404. | Sözleşme 9.3 "PUT'ta version zorunlu". | API |
| 2026-12-13 | Katalog ve personelde silme yok, pasifleştirme var. | FK'ler ve geçmiş raporlar. | API, DB |
| 2026-12-13 | Oda durumunu yönetici yalnızca AVAILABLE ↔ MAINTENANCE değiştirir; diğer geçişler trigger'larda. | Tek sahip kuralı (11 Aralık kararı). | API |
| 2026-12-13 | Süresi dolan rezervasyonlar `ReservationExpiryJob` ile dakikada bir kapatılır; SESSION_CONTEXT kaynağı `JOB`, actor NULL. `app.jobs.enabled` (JOBS_ENABLED) ile kapatılabilir. | Audit'te sistem işi ayırt edilsin; birden çok backend kopyasında tek çalışsın. | API, DB |
| 2026-12-13 | Personel hesabında rol görevden türetilir: RECEPTION → RECEPTION, MANAGER → ADMIN; HOUSEKEEPING hesap açamaz. Yönetici kendi kaydını pasifleştiremez. | Yetki yükseltme ve kilitlenme önlemi. | API |
| 2026-12-13 | Otomatik deploy Mac'teki self-hosted runner'da, sabit `DEPLOY_DIR` klasöründe; gizli değerler GitHub Secrets'a değil yalnızca Mac'teki `.env`'e. `DEPLOY_ENABLED` değişkeni açılmadan iş çalışmaz. | Compose volume adları klasöre bağlı (veri kaybı riski); gizli bilgi tek yerde. | Deploy |
| 2026-12-13 | Frontend: React 19 + Vite 8 + TypeScript 7 strict + React Router 8, düz CSS; Node 24 (`.nvmrc`). Durum yönetimi kütüphanesi yok (yalnız React context + `useApi`). | Sözleşme 11.5; az bağımlılık, her satır açıklanabilir. | Frontend |
| 2026-12-13 | Tüm HTTP istekleri `api/client.ts` üzerinden; hata gövdesi tipli `ApiError`'a çevrilir; oturumlu istekte 401 gelirse oturum kapanır. | 401/403/404/409 her ekranda aynı biçimde ele alınsın. | Frontend |
| 2026-12-13 | Token `sessionStorage`'da, bitiş zamanıyla; açılışta `/auth/me` ile doğrulanır. | Sekme kapanınca oturum biter (sözleşme 11.5); pasifleşen hesap eski token'la devam edemez. | Frontend, güvenlik |
| 2026-12-13 | Para alanları frontend'de string kalır, hesaplanmaz; yalnız biçimlendirilir. | Kayan nokta yuvarlama hatası olmasın; toplamlar DB'de. | Frontend |
| 2026-12-13 | Müsaitlik arama değerleri adres çubuğunda (`/search?...&submitted=1`). | Yenilenebilir, paylaşılabilir; geri düğmesi önceki aramaya döner. | Frontend |
| 2026-12-13 | Geliştirmede `VITE_API_URL` boş, Vite proxy `/api` → `localhost:8080`; canlıda Cloudflare Pages ortam değişkeni. Pages `main`'den kendisi derler (`frontend/`, `npm ci && npm run build`, `dist`). | Geliştirmede CORS gerekmez; frontend Mac'e bağlı değil. | Frontend, deploy |
| 2026-12-14 | Rezervasyon oluşturma ayrı sayfa değil; müsaitlik sonucundaki düğme `POST /reservations` yapıp ayrıntı/ödeme sayfasına gider. | Tek adım daha az; hold süresi boşa harcanmaz. | Frontend |
| 2026-12-14 | Ödeme/iptal/check-out'ta idempotency anahtarı aynı istek içeriği için korunur, içerik değişince yenilenir. | Ağ tekrarında çift tahsilat olmasın; farklı istek eski anahtarla çakışmasın. | Frontend |
| 2026-12-14 | Frontend'de para toplamları yalnız kuruş tam sayısıyla ve yalnız ön kontrol için; kesin kural prosedürlerde. | Float hatası yok; tek doğruluk kaynağı DB. | Frontend |
| 2026-12-14 | Resepsiyon ekranlarında otel: RECEPTION token'daki otel, ADMIN seçim kutusu (sessionStorage). Alt sayfalara outlet context ile verilir. | Backend `resolveHotel` kuralıyla aynı; her sayfa otel bulmasın. | Frontend |
| 2026-12-14 | `GET /reception/reservations/{id}/stay` eklendi (check-in yoksa 404). | Hesap ve check-out stayId ister; ekran rezervasyondan gelir. | API |
| 2026-12-14 | Oda panosu salt okunur; oda durumunu yalnız trigger'lar ve yöneticinin bakım işlemi değiştirir. | Tek sahip kuralı (11 Aralık kararı). | Frontend |
| 2026-12-15 | Aylık doluluk ve tahsilat iki ayrı tek-serili grafik (çift y-ekseni yok); her grafiğin altında tablo görünümü. | Farklı ölçekler yanıltmasın; erişilebilirlik. | Frontend |
| 2026-12-15 | Recharts yalnız raporlar sayfasında, `React.lazy` ile ayrı dosyada. | Misafirin indirdiği ana paket ~350 kB'de kalsın. | Frontend |
| 2026-12-15 | Yönetici formları tek `RecordForm` bileşeni + `useRecordEditor` kancasıyla; PUT'ta okunan `version` gönderilir. | Altı ekranda aynı ekle/düzenle/409 davranışı. | Frontend |
| 2026-12-15 | Kod alanları (otel, oda tipi, hizmet kodu) düzenlemede kilitli; yalnız yeni kayıtta girilir. | Kod kalıcı tanıtıcı (raporda hizmet kodu, seed eşleşmeleri). | Frontend |
| 2026-12-15 | ADMIN girişte `/admin`'e gider; resepsiyon ekranlarına menüden otel seçerek girer. | Yöneticinin ana işi raporlar ve tanımlar. | Frontend |
