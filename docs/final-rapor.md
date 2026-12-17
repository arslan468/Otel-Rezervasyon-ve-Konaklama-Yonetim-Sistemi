# Anadolu Hotels: Otel Rezervasyon ve Konaklama Yönetim Sistemi

**Ders:** Veritabanı Yönetim Sistemleri, 2026–2027
**Ekip:** Mehmet Alp ARSLAN, Efe Burak TİRYAKİ
**Depo:** https://github.com/arslan468/Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi
**Teslim:** 25 Aralık 2026

> Bu rapor depodaki ayrıntılı belgelerin özetidir. Her bölümün sonunda kanıtın bulunduğu dosya
> verilir. Sayılar 17. gün (16 Aralık 2026) itibarıyla günceldir.

## İçindekiler

1. Amaç ve kapsam
2. Mimari
3. Veritabanı tasarımı ve normalizasyon
4. Trigger, procedure, fonksiyon ve view'lar
5. Transaction ve ROLLBACK
6. Eşzamanlılık ve çakışma önleme
7. İndeksleme ve performans karşılaştırması
8. Örnek veri
9. Backend
10. Frontend
11. Test
12. Güvenlik
13. Canlı ortam
14. Ek puan maddeleri
15. Ekip çalışması ve GitHub düzeni
16. Sınırlar ve geliştirme önerileri

---

## 1. Amaç ve kapsam

Sistem, dört şehirde (İstanbul, Ankara, Sivas, Çankırı) oteli olan bir zincirin günlük işini yönetir.

- **Misafir:** kayıt olur, tarih ve oda tipine göre boş oda arar, rezervasyon yapar, öder veya iptal eder, geçmiş konaklamalarını görür.
- **Resepsiyon:** günün giriş ve çıkışlarını görür, check-in yapar, ek hizmet ekler, check-out'ta hesabı kapatıp ödeme alır, gelmeyen misafiri işaretler, temizliği takip eder.
- **Yönetici:** otel, oda tipi, sezon fiyatı, oda, ek hizmet ve personel tanımlarını yönetir, aylık doluluk ve gelir raporlarını grafikle izler, işlem geçmişini inceler.

Ödevin en önemli kuralı olan **"aynı oda çakışan tarihlerde iki kez satılamaz"** ve diğer kritik kurallar
uygulama kodunda değil, **veritabanında** uygulanır. Backend yalnızca procedure'leri çağırır. Bir
geliştirici yanlışlıkla doğrudan tabloya yazmaya çalışsa bile kısıtlar ve trigger'lar buna izin vermez.

## 2. Mimari

```
Tarayıcı (React)  ──HTTPS──>  Spring Boot REST API  ──JDBC──>  SQL Server 2022
 Cloudflare Pages              Docker (Mac)                       Docker (Mac)
                               Cloudflare Tunnel ile yayında       dışarıya kapalı
```

| Katman | Görev | Örnek |
| --- | --- | --- |
| Controller | HTTP isteğini alır, doğrular, DTO döner | `ReservationController` |
| Service | Yetki ve iş akışı (hangi procedure, hangi sırayla) | `ReceptionService.checkOut` |
| Repository | Procedure çağrısı veya SQL sorgusu | `ReceptionRepository`, `ProcedureExecutor` |
| Entity | Tabloların Java modeli (13 ödev tablosu + otel), salt okunur | `entity/Reservation`, `entity/Stay` |
| Veritabanı | Kurallar: kısıt, trigger, procedure, transaction | `usp_check_out` |

Entity sınıfları (`backend/.../entity/`) tabloları ve aralarındaki yabancı anahtarları
`@ManyToOne` ilişkileriyle modeller. Uygulama açılırken Hibernate `ddl-auto: validate` ile her
entity'yi gerçek şemayla karşılaştırır; sütun veya tür uymazsa uygulama açılmaz. Entity'ler
`@Immutable`'dır: yazmalar iş kurallarını uygulayan procedure'lerden geçer, ORM bunları atlayamaz.

`ProcedureExecutor` her çağrıda işlemi yapan kullanıcıyı ve kaynağı (API veya JOB) SQL Server'ın
`SESSION_CONTEXT`'ine yazar. Audit trigger'ları "kim yaptı" bilgisini buradan okur.

Veritabanı hataları sabit numaralarla (51001–51010) atılır. `SqlErrorTranslator` bunları HTTP
durumlarına çevirir. Örneğin 51001 -> 409 ROOM_UNAVAILABLE, 51004 -> 400 PAYMENT_AMOUNT_MISMATCH.
Kullanıcı hiçbir zaman ham SQL hata metni görmez.

## 3. Veritabanı tasarımı ve normalizasyon

### 3.1 ER diyagramı

![ER diyagramı](images/er-diagram.png)

Kaynak: `docs/er-diagram.mmd` (Mermaid). Vektörel sürüm: `docs/images/er-diagram.svg`.

### 3.2 Tablolar

Ödevin istediği 13 tablonun hepsi vardır; 11 tablo da ihtiyaçtan doğdu. Toplam **24 tablo**.

| Ödevdeki ad | Tablo | Not |
| --- | --- | --- |
| OdaTipi | `room_types` | Otele bağlı (çoklu otel) |
| Oda | `rooms` | `status`: AVAILABLE, OCCUPIED, CLEANING, MAINTENANCE |
| SezonFiyati | `season_prices` | `[start_date, end_date)` yarı açık aralık |
| Misafir | `guests` | Belge türü + ülke + numara |
| Kullanici | `users` | Rol GUEST / RECEPTION / ADMIN; misafire veya personele bağlı |
| Personel | `staff` | Görev RECEPTION / HOUSEKEEPING / MANAGER |
| Rezervasyon | `reservations` | PENDING, CONFIRMED, CHECKED_IN, COMPLETED, CANCELLED, EXPIRED, NO_SHOW |
| Konaklama | `stays` | Gerçek giriş-çıkış zamanı ve işlemi yapan personel |
| EkHizmet | `extra_services` | Otel bazında fiyat |
| KonaklamaHizmeti | `stay_services` | Adet, işlem anındaki birim fiyat, iptal (VOID) bilgisi |
| Odeme | `payment_operations` + `payments` | İşlem başlığı + parçalar (bölünmüş ödeme, iade) |
| TemizlikKaydi | `cleaning_tasks` | PENDING -> IN_PROGRESS -> DONE |
| IslemLog | `audit_logs` | Yalnız trigger'lar yazar; önce/sonra JSON |

Ek tablolar: `hotels`, `amenities`, `hotel_amenities` (çoktan çoğa), `payment_methods`,
`reservation_guests` (odada kalan kişiler), `reservation_nights` (gece gece fiyat),
`room_night_locks` (oda-gece kilidi, çakışma önleme), `stay_adjustments` (geç çıkış ücreti),
`calendar_dates` (gece takvimi), `email_outbox` (e-posta kuyruğu), ayrıca kurulum geçmişi için
`schema_migrations`.

### 3.3 Normalizasyon

- **1NF:** Her sütun tek değer tutar. Bir otelin olanakları virgüllü liste değil, `hotel_amenities` ara tablosudur. Bir rezervasyondaki kişiler `reservation_guests` satırlarıdır.
- **2NF:** Bileşik anahtarlı tablolarda (`hotel_amenities`, `reservation_nights`, `room_night_locks`, `reservation_guests`) anahtar olmayan her sütun anahtarın tamamına bağlıdır. Örneğin `reservation_nights.unit_price` hem rezervasyona hem geceye bağlıdır.
- **3NF:** Geçişli bağımlılık yoktur. `rooms` tablosunda `hotel_id` tutulmaz, çünkü otel oda tipinden türetilir (oda -> oda tipi -> otel). Oda tipi adı, hizmet adı ve otel adı işlem tablolarında tekrar edilmez. Toplam tutarlar saklanmaz; `fn_stay_bill` ve view'lar hesaplar.

**Bilinçli olarak saklanan fiyatlar.** `reservation_nights.unit_price` ve `stay_services.unit_price`
ilk bakışta katalog fiyatının kopyası gibi görünür, ama değildir. Bunlar **işlem anında anlaşılan
fiyattır** ve bağımsız bir tarihsel gerçektir. Yönetici yarın sezon fiyatını değiştirse, dün
yapılmış rezervasyonun tutarı değişmemelidir. Bu yüzden 3NF'i bozan bir tekrar değildir.

**Kısıtlarla korunan kurallar (örnekler):** giriş < çıkış, en fazla 30 gece, kişi sayısı ≥ 1, ödeme
tutarı > 0, onaylanan rezervasyonda `confirmed_at` dolu, iptalde `cancelled_at` dolu, check-out
check-in'den sonra, SENT e-postada `sent_at` dolu.

Kaynak: `database/migrations/V001__catalog.sql`, `V002__transactions.sql`, `docs/project-contract.md` bölüm 7.

## 4. Trigger, procedure, fonksiyon ve view'lar

### 4.1 Trigger'lar (8)

| Trigger | Ödev maddesi | Ne yapar |
| --- | --- | --- |
| `tr_reservations_inventory` | **(1) çakışma** | Rezervasyon eklenince/değişince `room_night_locks`'a oda-gece satırları yazar; aynı oda-gece ikinci kez yazılamaz (PK). İptal, süre dolumu ve no-show'da kilitleri siler. Durum geçişlerini (PENDING -> CONFIRMED ...) denetler |
| `tr_stays_room_status` | **(2) oda durumu** | Check-in -> oda OCCUPIED; check-out -> oda CLEANING ve PENDING temizlik işi açılır |
| `tr_cleaning_tasks_room_status` | (2) devamı | Temizlik DONE -> oda AVAILABLE |
| `tr_reservations_audit` | **(3) log** | Rezervasyon değişikliklerini önce/sonra JSON olarak `audit_logs`'a yazar |
| `tr_payments_audit` | **(3) log** | Ödeme ve iadeleri `audit_logs`'a yazar |
| `tr_payments_validate` | Tutarlılık | Ödeme satırı sonradan değiştirilemez (yanlış ödeme iadeyle dengelenir); iade yalnız aynı rezervasyonun bir tahsilatına bağlanabilir |
| `tr_rooms_validate` | Tutarlılık | Aynı otelde aynı oda numarası olamaz |
| `tr_season_prices_validate` | Tutarlılık | Aynı oda tipinde aktif sezonlar çakışamaz |

### 4.2 Stored procedure'ler (13)

| Procedure | Ödev maddesi | Ne yapar |
| --- | --- | --- |
| `usp_find_available_rooms` | **(1) boş oda** | Tarih aralığı + oda tipi + kişi sayısı için boş oda sayısı ve gece gece fiyat |
| `usp_calculate_stay_total` | **(2) toplam tutar** | Konaklamanın oda (sezon fiyatları) + ek hizmet + ek ücret - ödenen hesabı |
| `usp_report_monthly` | **(3) aylık rapor** | Ay ay doluluk oranı, net tahsilat, konaklama geliri |
| `usp_report_period` | Rapor | Dönem özeti, oda tipine göre tahsilat, en çok satan hizmetler |
| `usp_create_reservation_hold` | Rezervasyon | Uygun odayı kilitleyerek seçer, 30 dk'lık PENDING blokaj açar |
| `usp_pay_reservation` | Ödeme | Tek/bölünmüş demo ödeme, CONFIRMED, e-posta kuyruğu |
| `usp_cancel_reservation` | İptal | 24 saat kuralıyla %50 veya %0 iade, bölünmüş ödemeye orantılı dağıtım |
| `usp_expire_reservations` | Süre dolumu | Süresi geçen PENDING'leri EXPIRED yapar (dakikalık iş) |
| `usp_mark_no_show` | Gelmeme | Ertesi gün 14.00'ten sonra personel kararıyla NO_SHOW |
| `usp_check_in` | Check-in | Ödenmiş rezervasyon, hazır oda, doğru gün kontrolü |
| `usp_add_stay_service` / `usp_void_stay_service` | Ek hizmet | Hizmet ekleme ve gerekçeli iptal |
| `usp_check_out` | **Transaction** | Bölüm 5 |

### 4.3 Fonksiyonlar (8) ve view'lar (4)

Fonksiyonlar: `fn_istanbul_now` (tüm saat kararları İstanbul saatine göre), `fn_actor_can_act`
(yetki: misafir kendi kaydını, resepsiyon kendi otelini görür), `fn_night_prices` (her gece için
geçerli sezon fiyatı, yoksa temel fiyat), `fn_stay_bill` (hesabın tek formülü), `fn_report_period`,
`fn_report_room_type_collection`, `fn_report_top_services`, `fn_is_report_admin`.

| View | Ödev maddesi | Kullanan ekran |
| --- | --- | --- |
| `vw_today_arrivals_departures` | **(1) bugünkü giriş/çıkış** | Resepsiyon "Bugün" |
| `vw_room_operational_status` | **(2) oda durumu ve son temizlik** | Resepsiyon oda panosu |
| `vw_reservation_balance` | Bakiye | Rezervasyon ayrıntısı |
| `vw_cleaning_durations` | Temizlik süreleri (bekleme, çalışma, toplam dakika) | Ekranda yok; SQL ile raporlama |

Bütün procedure'ler API'den çağrılır (`usp_expire_reservations` dakikalık iş üzerinden). Kanıt:
`database/tests/04–11`.

## 5. Transaction ve ROLLBACK

Ödevin istediği transaction check-out'tur. `usp_check_out` şu adımları **tek transaction'da** yapar:

1. Konaklamayı ve rezervasyonu kilitler (`sp_getapplock` + `UPDLOCK`).
2. İstenmişse geç çıkış ücretini (son gece × 2) `stay_adjustments`'a ekler.
3. Bakiyeyi `fn_stay_bill` ile hesaplar. Gelen ödeme parçaları bakiyeye **tam eşit** değilse 51004 atar.
4. Ödeme işlemini ve satırlarını yazar.
5. Çıkış saatini yazar. Trigger odayı CLEANING yapar ve temizlik işi açar.
6. Rezervasyonu COMPLETED yapar, kalan gece kilitlerini boşaltır.

`SET XACT_ABORT ON` ve `TRY/CATCH` ile herhangi bir adım hata verirse `ROLLBACK` yapılır.
Yarım ödeme, açık kalan oda ya da kapanmış ama ödenmemiş konaklama oluşamaz.

**Kanıt 1 (veritabanı):** `database/tests/10_check_out_and_rollback.sql`, check-out'un son
adımında geçici bir trigger ile bilerek hata ürettirir. Önce ve sonra verisini karşılaştırır, CI
günlüğüne yazar: `10 rollback kanıtı: önce [...] sonra [...]`. İkisi aynıdır.

**Kanıt 2 (uçtan uca):** Postman 04 klasörü yanlış tutarla check-out dener (400). Ardından
konaklamanın açık, rezervasyonun CHECKED_IN, hesabın aynı ve odanın OCCUPIED kaldığını gösterir.

Ödeme (`usp_pay_reservation`) ve iptal de aynı kalıptadır.

## 6. Eşzamanlılık ve çakışma önleme

Aynı odaya aynı anda iki istek gelirse ne olur? Üç katmanlı güvence:

1. `usp_create_reservation_hold`, uygun odayı `UPDLOCK, HOLDLOCK` ile seçer. İkinci istek bekler, sonra başka boş odaya düşer ya da oda kalmadıysa 51001 alır.
2. `room_night_locks` tablosunun birincil anahtarı `(room_id, night_date)`'tir. Bir hata yüzünden iki işlem aynı satırı yazmaya kalksa bile veritabanı reddeder. Son güvence budur.
3. Aynı rezervasyona eşzamanlı işlemler (ör. ödeme ve iptal) `sp_getapplock 'reservation:<id>'` ile sıraya girer.

Tekrarlanan istekler (ağ koptu, "Öde"ye iki kez basıldı) `UNIQUE(reservation_id, operation_type)`
sayesinde ikinci tahsilat üretmez. Yönetici formlarında iki kişinin aynı kaydı aynı anda
düzenlemesi `rowversion` ile yakalanır (409 VERSION_CONFLICT).

Kanıt: `database/tests/04_reservation_overlap.sql`, Postman 03 klasörü (odalar dolana kadar blokaj, sonra 409).

## 7. İndeksleme ve performans karşılaştırması

`V010`'da 14 performans indeksi tanımlandı. Ödevin saydığı sütunlar: rezervasyon tarihleri
(`IX_reservations_room_dates`, `IX_reservations_check_in`), oda numarası (`IX_rooms_number`),
misafir e-postası (`IX_guests_email`).

Ölçüm ayrı bir veritabanında, 60.000 rezervasyonla yapıldı (1 ısınma + 5 ölçüm, medyan):

| Sorgu | İndekssiz | İndeksli | Plan |
| --- | --- | --- | --- |
| Odanın tarih aralığında müsaitliği | 521 sayfa | 3 sayfa | Clustered Index Scan -> Index Seek |
| Misafirin son 20 rezervasyonu | 521 sayfa | 2 sayfa | Scan + Sort -> Index Seek (Sort yok) |

Süre bu boyutta milisaniyenin altında kaldığı için karşılaştırma mantıksal okuma sayısına
dayanır. Okuma sayısı makinenin yükünden bağımsızdır. İndekssiz sorgu tablo büyüdükçe doğrusal
yavaşlar; indeksli sorgu B-ağacında birkaç sayfa iner.

Bedel: her indeks yazma işlemlerinde güncellenir. Bu yüzden yalnızca gerçekten kullanılan sorgular
için indeks eklendi.

Kaynak ve tüm tablo: `docs/index-benchmark.md`. Betik her PR'da yeniden çalışır; indeks okuma
sayısını düşürmezse CI kırmızı olur.

## 8. Örnek veri

| Ödevin istediği | Projede |
| --- | --- |
| ≥ 20 oda | 80 oda (4 otel × 20: 10 standart, 6 deluxe, 4 suit) |
| ≥ 50 misafir | 200 misafir |
| ≥ 200 rezervasyon | 800 rezervasyon |

Veri **bugüne göre** üretilir: geçmiş, şu an otelde olan ve gelecek rezervasyonlar; bütün
durumlar (tamamlanan, iptal, süresi dolan, gelmeyen); ödemeler, iadeler, ek hizmetler ve temizlik
kayıtları. Veri doğrudan tablolara değil, kuralları koruyan sırayla yazılır (önce PENDING, sonra
onay, sonra check-in...). Böylece trigger'lar örnek veri için de çalışır.

Kanıt: `database/seed/002_demo_data.sql`, `database/tests/08_demo_data_integrity.sql`.

## 9. Backend

- **Teknoloji:** Java 21, Spring Boot 4.1, Spring Security, JdbcTemplate (procedure'ler ve sorgular) + JPA entity'leri (tablo modeli, açılışta şema doğrulaması).
- **Kimlik doğrulama:** `POST /auth/login` BCrypt ile parolayı doğrular, 60 dakikalık HS256 JWT döner. Token'da kullanıcı no, rol, yayıncı ve bitiş zamanı vardır.
- **Yetkilendirme:** URL düzeyinde rol (`/admin/**` ADMIN, `/reception/**` RECEPTION ve ADMIN, `/me/**` GUEST), kayıt düzeyinde `fn_actor_can_act`. Misafir başkasının rezervasyonunu 404 olarak görür (varlığı bile sızmaz).
- **Uç noktalar:** Katalog ve müsaitlik (herkese açık), rezervasyon/ödeme/iptal, resepsiyon (bugün, check-in, hizmet, hesap, check-out, no-show, oda panosu, temizlik), yönetici (katalog CRUD, personel, raporlar, işlem geçmişi). GET, POST, PUT ve DELETE kullanılır. Yönetici oda tipi, oda, sezon fiyatı, ek hizmet ve personeli silebilir: hiç kullanılmamış kayıt silinir (204), kullanılmış kayıt FK yüzünden 409 IN_USE alır ve pasifleştirilir (bölüm 16). Tam liste: Swagger `/swagger-ui.html`.
- **Zamanlanmış işler:** `ReservationExpiryJob` (dakikada bir süre dolumu), `EmailOutboxJob` (dakikada bir onay e-postası).

## 10. Frontend

React 19 + TypeScript (strict) + Vite. Ekranlar yalnızca gerçek API'den veri alır.

| Rol | Ekranlar |
| --- | --- |
| Herkes | Ana sayfa, otel ayrıntısı, müsaitlik araması, kayıt, giriş |
| Misafir | Rezervasyonlarım, rezervasyon ayrıntısı (30 dk sayaç, bölünmüş ödeme, iptal ve iade bilgisi, odada kalacak kişiler) |
| Resepsiyon | Bugün (giriş/çıkış listesi), rezervasyon arama, check-in, ek hizmet, hesap ve check-out (geç çıkış seçeneği), no-show, oda panosu, temizlik işleri |
| Yönetici | Raporlar (dönem özeti, aylık doluluk ve tahsilat grafikleri), katalog (otel, oda tipi, sezon fiyatı, oda, ek hizmet), personel ve hesap açma, işlem geçmişi |

Para tutarları frontend'de hesaplanmaz, backend'in metin olarak gönderdiği değer gösterilir.
Böylece kayan nokta yuvarlama hatası olmaz ve tek doğruluk kaynağı veritabanıdır.

## 11. Test

| Katman | Sayı | Araç |
| --- | --- | --- |
| SQL testleri | 14 dosya | Gerçek SQL Server 2022 |
| İndeks ölçümü | 1 betik | 60.000 satır |
| Backend birim testleri | 119 | JUnit 5, Mockito, `@WebMvcTest` |
| Uçtan uca API | 41 istek, 5 klasör | Postman + newman, gerçek backend ve veritabanı |
| Frontend | tip denetimi + derleme | `tsc -b`, Vite |

Hepsi her PR'da GitHub Actions'ta koşar. Postman testi, backend'i canlıdaki gibi az yetkili
`otel_app` kullanıcısıyla başlatır.

Uçtan uca testler birim testlerin göremediği dört gerçek hata yakaladı ve düzeltildi:
1. Türkçe collation'da `LOWER('I')` noktasız ı verdiği için demo misafir e-postası bozuktu.
2. Örnek veri sabah yüklenince bazı check-in saatleri gelecekte kalıyordu ve check-out'u engelliyordu.
3. Var olmayan adres 404 yerine 500 dönüyordu.
4. Yönetici yeni oda veya yeni sezon fiyatı eklerken 500 alıyordu: SQL Server, trigger'ı olan tabloda `INSERT ... OUTPUT` cümlesine `INTO` olmadan izin vermez (hata 334). id artık bir tablo değişkenine yazılıp oradan okunuyor (Gün 18, Postman 05).

İş kuralı -> test eşlemesinin tamamı: `docs/test-report.md`.

## 12. Güvenlik

- Parolalar BCrypt ile saklanır. JWT HS256 ile imzalanır; kurcalanmış, rolü değiştirilmiş veya `alg=none` token 401 alır (Postman 02).
- Backend veritabanına `sa` ile değil, yalnız okuma, yazma ve procedure çalıştırma yetkisi olan `otel_app` ile bağlanır.
- Bütün SQL parametrelidir. Procedure'ler JSON girdiyi `OPENJSON` ile tipli okur.
- Gizli bilgiler (veritabanı şifreleri, JWT anahtarı, demo parolası, e-posta şifresi) depoda yoktur; yalnızca sunucudaki `.env` dosyasındadır. CI her çalıştırmada rastgele değer üretir.
- Hata yanıtları SQL metni veya yığın izi içermez, yalnızca kod, Türkçe mesaj ve iz numarası içerir.
- CORS yalnızca frontend adresine izin verir.

## 13. Canlı ortam

Backend ve SQL Server, Alp'in Mac'inde Docker Compose ile çalışır ve Cloudflare Tunnel ile
`api.otel.<alan-adı>` adresinde yayınlanır. SQL Server dışarıya hiç açılmaz. Frontend Cloudflare
Pages'te (`otel.<alan-adı>`) barınır. `main`'e birleşen her değişiklik, CI yeşilse Mac'teki GitHub
runner tarafından otomatik yayınlanır: kod güncellenir, yeni migration'lar uygulanır, backend
yeniden derlenir ve sağlık kontrolü beklenir.

Kurulum, yedek ve canlı kontrol listesi: `docs/deploy.md`.

## 14. Ek puan maddeleri

| Madde | Uygulama |
| --- | --- |
| Rezervasyon onayında e-posta | Ödeme transaction'ı e-postayı `email_outbox`'a yazar (outbox deseni). `EmailOutboxJob` dakikada bir gönderir; 3 deneme, kilitli satırı atlayan atomik sahiplenme. E-posta sunucusu çökse bile onay geri alınmaz |
| Çoklu otel | 4 otel; oda tipi, hizmet ve fiyatlar otel bazında; resepsiyonist yalnız kendi otelini görür, yönetici hepsini |
| Raporların grafikle gösterimi | Aylık doluluk (çizgi) ve net tahsilat (çubuk) grafikleri, her birinin altında tablo görünümü |

## 15. Ekip çalışması ve GitHub düzeni

- 18 günlük plan, günde iki commit: biri Alp, biri Efe (`docs/roadmap-18-gun.md`).
- Her gün konu adlı bir dalda çalışıldı (`feat/...`, `docs/...`) ve pull request ile birleştirildi. 16 Aralık itibarıyla 16 PR birleşti.
- Commit mesajları türüne göre önekli: `feat`, `fix`, `test`, `docs`, `ci`, `chore`.
- `main`'e yalnızca CI'ı yeşil olan PR'lar alındı.
- Her günün özeti ve "bunu nasıl anlatırım" notları `docs/handover.md`'de, tasarım kararları gerekçeleriyle `docs/decisions.md`'de.
- Bütün kod dosyalarında Türkçe açıklama satırları vardır: ne yapıyor, neden böyle, nereyle bağlantılı.

## 16. Sınırlar ve geliştirme önerileri

- **Silme kuralı:** Ödev yönetici için "silebilecek" der. Oda tipi, oda, sezon fiyatı, ek hizmet ve personel `DELETE` ile silinebilir, ama yalnız hiçbir işlemde kullanılmamışsa (ör. yanlış girilmiş kayıt). Kullanılmış kaydı yabancı anahtarlar (`NO ACTION`) korur: SQL Server 547 hatası verir, API 409 IN_USE döner ve ekran pasifleştirmeyi önerir. Böylece raporlar ve işlem geçmişi hiçbir zaman bozulmaz. Otel silinmez, yalnız pasifleştirilir (`docs/decisions.md`, 17 Aralık).
- **Ödemeler demo:** Gerçek ödeme altyapısı yoktur; tutar kuralları ve transaction gerçektir.
- **Tek odalı rezervasyon:** Bir rezervasyon tek oda içindir.
- Frontend için otomatik bileşen testi yoktur. Güvence tip denetimi ve uçtan uca API testleridir.
- Yük testi yapılmadı. Eşzamanlılık güvencesi kilit tasarımı ve kısıtlarla sağlandı.
- Geliştirme önerileri: gerçek ödeme sağlayıcısı, çok odalı rezervasyon, şifre sıfırlama, misafir yorumlarının yönetimi.
