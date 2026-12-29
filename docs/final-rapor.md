# Otel Rezervasyon ve Konaklama Yönetim Sistemi: Proje Raporu

| | |
| --- | --- |
| **Ders** | Veritabanı Yönetim Sistemleri, 2026–2027 |
| **Proje adı** | Anadolu Hotels |
| **Ekip** | Grup 17: Mehmet Alp ARSLAN ([arslan468](https://github.com/arslan468)), Efe Burak TİRYAKİ ([EfeBurak-Tiryaki](https://github.com/EfeBurak-Tiryaki)) |
| **Depo** | https://github.com/arslan468/Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi |
| **Canlı site** | https://otel.mehmetalparslan.com.tr |
| **Tanıtım videosu** | https://youtu.be/HNh0-ULfQwg |
| **Rapor tarihi** | 27 Aralık 2026, `main` dalının `ebabfe7` sürümü |

> Bu rapordaki nesne sayıları, sorgu çıktıları ve ölçümler 27 Aralık 2026'da boş bir SQL Server 2022
> konteynerine yapılan sıfırdan kurulumdan alındı. Örnek veri "bugüne göre" üretildiği için başka bir
> gün kurulumda tarihler ve rapor tutarları değişir; satır sayıları ve kurallar değişmez.

## İçindekiler

1. [Amaç, kapsam ve gereksinimler](#1-amaç-kapsam-ve-gereksinimler)
2. [Mimari](#2-mimari)
3. [Veritabanı tasarımı](#3-veritabanı-tasarımı)
4. [Trigger, procedure, fonksiyon ve view'lar](#4-trigger-procedure-fonksiyon-ve-viewlar)
5. [Transaction ve ROLLBACK](#5-transaction-ve-rollback)
6. [Eşzamanlılık ve çakışma önleme](#6-eşzamanlılık-ve-çakışma-önleme)
7. [Önemli sorgular](#7-önemli-sorgular)
8. [Performans ve indeksleme](#8-performans-ve-indeksleme)
9. [Migration'lar ve örnek veri](#9-migrationlar-ve-örnek-veri)
10. [Backend ve güvenlik](#10-backend-ve-güvenlik)
11. [Frontend](#11-frontend)
12. [Test](#12-test)
13. [Kurulum ve çalıştırma](#13-kurulum-ve-çalıştırma)
14. [Canlı ortam](#14-canlı-ortam)
15. [Geliştirme süreci](#15-geliştirme-süreci)
16. [Sonuç, sınırlar ve öneriler](#16-sonuç-sınırlar-ve-öneriler)
17. [Ek A: Veri sözlüğü](#ek-a-veri-sözlüğü)
18. [Ek B: Postman koleksiyonu](#ek-b-postman-koleksiyonu)

---

## 1. Amaç, kapsam ve gereksinimler

Proje, bir otel işletmesinin rezervasyon, konaklama, ödeme, ek hizmet, temizlik ve personel süreçlerini
yöneten bir sistemdir. Amaç; ilişkisel tasarım, normalizasyon, çok tablolu sorgular, trigger, stored
procedure, view, transaction ve indeksleme konularını çalışan bir uygulama üzerinde göstermektir.
Örnek işletme, dört şehirde (İstanbul, Ankara, Sivas, Çankırı) oteli olan bir zincirdir.

| Rol | Yapabildikleri |
| --- | --- |
| **Misafir** | Kayıt olur, tarih ve oda tipine göre boş oda arar, rezervasyon yapar, öder veya iptal eder, geçmiş konaklamalarını görür |
| **Resepsiyon** | Günün giriş ve çıkışlarını görür, check-in yapar, ek hizmet ekler, check-out'ta hesabı kapatıp ödeme alır, gelmeyen misafiri işaretler, temizliği izler (yalnız kendi oteli) |
| **Yönetici** | Otel, oda tipi, sezon fiyatı, oda, ek hizmet ve personeli yönetir, doluluk ve gelir raporlarını, işlem geçmişini görür (tüm oteller) |

En önemli iş kuralı, **aynı odanın çakışan tarihlerde iki kez rezerve edilememesidir**. Bu ve diğer kritik
kurallar uygulama kodunda değil veritabanında uygulanır. Kayıt API'den, seed betiğinden ya da elle
yazılmış bir `INSERT`'ten gelse de aynı kısıt ve trigger'lardan geçer.

### Ödev gereksinimleri ve karşılıkları

| Gereksinim | İstenen | Projede | Kanıt |
| --- | --- | --- | --- |
| Tablolar | 13 zorunlu tablo | 24 tablo | Bölüm 3, `tests/01`, `02` |
| Normalizasyon ve ER | En az 3NF | 3NF, ER diyagramı | Bölüm 3 |
| Trigger | En az 3 | 8 | Bölüm 4.1, `tests/04`, `05`, `09`, `10` |
| Stored procedure | En az 3 | 13 | Bölüm 4.2, `tests/06`–`11` |
| View | En az 2 | 4 | Bölüm 4.4, `tests/11` |
| Transaction | Check-out, hata olursa ROLLBACK | `usp_check_out` | Bölüm 5, `tests/10` |
| İndeksleme | Sık sorgulanan sütunlar, süre farkı | 14 performans indeksi, ölçüm | Bölüm 8, `tests/12` |
| Örnek veri | 20 oda, 50 misafir, 200 rezervasyon | 80 oda, 200 misafir, 800 rezervasyon | Bölüm 9, `tests/08` |
| Backend | REST, katmanlı mimari, JWT, 3 rol | 58 uç nokta | Bölüm 10 |
| Frontend | Misafir, resepsiyon, yönetici ekranları | React uygulaması | Bölüm 11 |
| API testi | Postman veya Swagger | Her ikisi, 41 istek | Bölüm 12 |
| Ek puan | E-posta, çoklu otel, grafikli rapor | Üçü de | Bölüm 4.5, 3, 11 |

Maddelerin tek tek dökümü: [teslim-kontrol-listesi.md](teslim-kontrol-listesi.md).

## 2. Mimari

```mermaid
flowchart LR
    T["Tarayıcı"]
    subgraph CF["Cloudflare"]
        P["Pages<br/>React uygulaması"]
        W["Worker: otel-api<br/>API köprüsü"]
        TN["Tunnel: otel-mac"]
    end
    subgraph MAC["Ekip bilgisayarı, Docker Compose"]
        C["cloudflared"]
        B["backend<br/>Spring Boot :8080"]
        S[("sqlserver<br/>SQL Server 2022 :1433")]
    end
    T -->|"HTTPS, sayfa"| P
    T -->|"HTTPS, API"| W
    W -->|"Workers VPC"| TN --> C --> B -->|"JDBC"| S
```

| Bileşen | Teknoloji | Görevi |
| --- | --- | --- |
| Frontend | React 19, TypeScript 7, Vite 8 | Statik dosya olarak Cloudflare Pages'te yayınlanır |
| API köprüsü | Cloudflare Worker | Gelen API isteğini değiştirmeden tünelin içindeki backend'e iletir; backend'e ulaşamazsa 502 döner |
| Tünel | Cloudflare Tunnel | Bilgisayardan Cloudflare'e **dışa doğru** bağlantı açar; modemde port açmak veya sabit IP gerekmez |
| Backend | Java 21, Spring Boot 4.1 | Kimlik doğrulama, yetki, procedure çağrıları |
| Veritabanı | SQL Server 2022 | Veri ve iş kuralları; portu yalnız `127.0.0.1`'e bağlıdır, internete kapalıdır |

**Neden bu yapı?** Cloudflare SQL Server barındırmaz; bu yüzden veritabanı ve backend ekip
bilgisayarında Docker'da çalışır. Tünelin genel bir adresi yoktur, ona yalnızca Worker ulaşır. Böylece
alan adının DNS kayıtları taşınmadan, tek bir CNAME eklenerek site yayına alınabildi.

### Backend katmanları

| Katman | Görev | Örnek |
| --- | --- | --- |
| Controller | HTTP isteğini alır, girdiyi doğrular, DTO döner | `ReservationController` |
| Service | Yetki ve iş akışı | `ReceptionService` |
| Repository | Procedure çağrısı veya parametreli SQL | `ProcedureExecutor`, `ReceptionRepository` |
| Entity | Tabloların Java modeli, salt okunur (`@Immutable`) | `Reservation`, `Stay` |
| Veritabanı | Kısıt, trigger, procedure, transaction | `usp_check_out` |

Uygulama açılırken Hibernate `ddl-auto: validate` ile 14 entity'yi gerçek şemayla karşılaştırır; uyuşmazlık
varsa uygulama açılmaz. Yazma işlemleri ORM üzerinden değil, kuralları uygulayan procedure'lerden geçer.

## 3. Veritabanı tasarımı

### 3.1 ER diyagramı

![ER diyagramı](images/er-diagram.png)

Kaynak: [er-diagram.mmd](er-diagram.mmd), büyütülebilir sürüm: [er-diagram.svg](images/er-diagram.svg).
Diyagram kaz ayağı gösterimindedir: `||` tam bir, `|o` sıfır veya bir, `o{` sıfır veya çok.

### 3.2 Tablolar

Şemada **24 tablo** vardır: ödevin istediği 13 tablo ve ihtiyaçtan doğan 11 ek tablo. Kurulum geçmişini
tutan teknik `schema_migrations` tablosu bu sayıya dahil değildir. Bütün sütunlar [Ek A](#ek-a-veri-sözlüğü)'dadır.

**Ödevin istediği 13 tablo**

| Ödevdeki ad | Tablo | İçerik ve tasarım notu |
| --- | --- | --- |
| OdaTipi | `room_types` | Standart, deluxe, suit; kapasite ve temel fiyat. Otele bağlıdır, aynı tipin fiyatı şehre göre değişir |
| Oda | `rooms` | Numara, kat, durum: AVAILABLE (boş), OCCUPIED (dolu), CLEANING (temizlikte), MAINTENANCE (bakımda) |
| SezonFiyati | `season_prices` | Oda tipi, `[başlangıç, bitiş)` aralığı, gecelik fiyat |
| Misafir | `guests` | Ad, soyad, belge (TC kimlik veya pasaport), telefon, e-posta, doğum tarihi |
| Kullanici | `users` | E-posta, BCrypt parola özeti, rol; ya bir misafire ya bir personele bağlıdır |
| Personel | `staff` | Görev: RECEPTION, HOUSEKEEPING, MANAGER; işe giriş tarihi |
| Rezervasyon | `reservations` | Misafir, oda, tarihler, kişi sayısı, durum, oluşturma zamanı |
| Konaklama | `stays` | Gerçek giriş ve çıkış zamanı, işlemleri yapan personel |
| EkHizmet | `extra_services` | Hizmet adı ve otel bazında birim fiyat |
| KonaklamaHizmeti | `stay_services` | Konaklama, hizmet, adet, tarih, işlem anındaki fiyat |
| Odeme | `payments` | Tutar, ödeme türü, tahsilat veya iade, tarih |
| TemizlikKaydi | `cleaning_tasks` | Oda, personel, zamanlar, durum |
| IslemLog | `audit_logs` | Yalnız trigger'lar yazar; önceki ve sonraki değerler JSON |

**Ek 11 tablo ve gerekçeleri**

| Tablo | Neden gerekli |
| --- | --- |
| `hotels` | Çoklu otel desteği (ek puan) |
| `amenities`, `hotel_amenities` | Otel olanakları; çoktan çoğa ilişki ara tabloyla kurulur |
| `payment_methods` | Ödeme türü serbest metin yerine katalogdan seçilir |
| `payment_operations` | Bir işlemin birden çok ödeme parçası olabilir; aynı işlem iki kez açılamaz |
| `reservation_guests` | Odada kalacak kişiler (çoktan çoğa) |
| `reservation_nights` | Her gecenin rezervasyon anında anlaşılan fiyatı |
| `room_night_locks` | Oda-gece kilidi; çift satışı birincil anahtarla engeller |
| `stay_adjustments` | Geç çıkış gibi katalogda olmayan ek ücretler |
| `calendar_dates` | 2025–2031 arası 2.556 gün; geceler bu takvimden üretilir |
| `email_outbox` | Onay e-postası kuyruğu (ek puan) |

### 3.3 Temel ilişkiler

Şemada 40 yabancı anahtar vardır. Hiçbirinde zincirleme silme (`CASCADE`) kullanılmadı: bağlı kaydı olan
satır silinemez, böylece mali geçmiş kaybolmaz.

| İlişki | Tür | Anlamı |
| --- | --- | --- |
| `hotels` → `room_types` → `rooms` | 1-N, 1-N | Odanın oteli oda tipinden bulunur |
| `room_types` → `season_prices` | 1-N | Bir tipin birçok sezonu olur |
| `guests` → `reservations` ← `rooms` | 1-N, 1-N | Rezervasyon bir misafirin bir odayı ayırmasıdır |
| `reservations` ↔ `guests` (`reservation_guests`) | N-N | Odada birden çok kişi kalabilir |
| `reservations` → `reservation_nights` | 1-N | Her gece ayrı satır ve ayrı fiyat |
| `reservations` → `stays` | 1-0..1 | Misafir gelirse konaklama oluşur (`UNIQUE`) |
| `stays` → `stay_services` ← `extra_services` | 1-N, 1-N | Konaklamada alınan hizmetler |
| `reservations` → `payment_operations` → `payments` | 1-N, 1-N | İşlem ve ödeme parçaları |
| `payments` → `payments` | 0..1-N | İade satırı asıl tahsilatını gösterir |
| `users` → `guests` veya `staff` | 0..1-1 | Hesap yalnız birine bağlanır (`CHECK`) |

### 3.4 Rezervasyonun yaşam döngüsü

```mermaid
stateDiagram-v2
    [*] --> PENDING: rezervasyon açıldı (30 dk)
    PENDING --> CONFIRMED: ödendi
    PENDING --> CANCELLED: iptal
    PENDING --> EXPIRED: süre doldu
    CONFIRMED --> CHECKED_IN: check-in
    CONFIRMED --> CANCELLED: iptal
    CONFIRMED --> NO_SHOW: gelmedi
    CHECKED_IN --> COMPLETED: check-out
    COMPLETED --> [*]
    CANCELLED --> [*]
    EXPIRED --> [*]
    NO_SHOW --> [*]
```

Bu geçişler dışındaki her değişikliği `tr_reservations_inventory` trigger'ı reddeder (hata 51003). Örneğin
iptal edilmiş bir rezervasyon yeniden onaylanamaz. Ödevdeki durumların karşılıkları: beklemede PENDING,
onaylı CONFIRMED, iptal CANCELLED, tamamlandı COMPLETED.

### 3.5 Normalizasyon

**1NF: her hücrede tek değer.** Bir otelin olanakları "Wi-Fi, otopark" gibi bir liste olarak değil,
`hotel_amenities` satırları olarak tutulur. Odada kalan kişiler de `reservation_guests` satırlarıdır.

**2NF: anahtarın bir parçasına bağımlılık yok.** Bileşik anahtarlı tablolarda anahtar dışı sütunlar anahtarın
tamamına bağlıdır. `reservation_nights` tablosunda `unit_price`, tek başına rezervasyona ya da geceye
değil, (`reservation_id`, `night_date`) çiftine bağlıdır.

**3NF: geçişli bağımlılık yok.** Üç örnek:

| Saklanmayan bilgi | Saklansaydı ne olurdu | Nereden bulunur |
| --- | --- | --- |
| `rooms` içinde otel | `oda → oda tipi → otel` geçişli bağımlılığı oluşurdu | `room_types.hotel_id` |
| `reservations` içinde toplam tutar | Geceler değişince eski tutar kalabilirdi | `SUM(reservation_nights.unit_price)` |
| `payments` içinde rezervasyon | `ödeme → işlem → rezervasyon` tekrarı oluşurdu | `payment_operations.reservation_id` |

**Fiyatın kopyalanması 3NF'i bozar mı?** Hayır. `reservation_nights.unit_price` ve `stay_services.unit_price`
bugünkü katalog fiyatı değil, işlem anında **anlaşılan** fiyattır. Yönetici yarın fiyatı değiştirse de dünkü
rezervasyonun tutarı aynı kalmalıdır. Yani bu, ayrı bir tarihsel bilgidir.

**Bilinçli türetilmiş veri.** `room_night_locks` satırları rezervasyon tarihlerinden üretilebilir. Yine de ayrı
tutulur, çünkü `(room_id, night_date)` birincil anahtarı çift satışı veritabanı motoruna garanti ettirir. Tabloyu
trigger yönettiği için rezervasyonla uyumsuz hale gelmez. `rooms.status` da aynı gerekçeyle yalnız
trigger'larla değişir (bakım durumu yöneticinin girdiği bağımsız bilgidir).

### 3.6 Kısıtlar

25 birincil anahtar (biri `schema_migrations`), 40 yabancı anahtar, 50 `CHECK`, 15 `UNIQUE` kısıtı ve 3 filtreli
benzersiz indeks vardır. Hepsinin adı açıkça verildi; hata mesajından hangi kuralın çiğnendiği anlaşılır.

| Kural | Kısıt |
| --- | --- |
| Giriş çıkıştan önce, en fazla 30 gece | `CK_reservations_dates`, `CK_reservations_max_nights` |
| Misafir hesabı personel yetkisi alamaz | `CK_users_role_link` |
| Çıkış zamanı ve çıkışı yapan personel birlikte dolar | `CK_stays_checkout_pair` |
| İade, mutlaka bir tahsilata bağlanır | `CK_payments_refund_link` |
| Bir oda-gece tek rezervasyona aittir | `PK_room_night_locks` |
| Bir odada tek açık temizlik işi olur | `UX_cleaning_tasks_open_room` (filtreli) |

## 4. Trigger, procedure, fonksiyon ve view'lar

### 4.1 Trigger'lar (8)

| Trigger | Tablo | Ne yapar |
| --- | --- | --- |
| `tr_reservations_inventory` **(ödev 1)** | `reservations` | Her geceyi `room_night_locks`'a yazar, çakışmayı 51001 ile reddeder, durum geçişlerini denetler, iptal ve süre dolumunda kilitleri siler |
| `tr_stays_room_status` **(ödev 2)** | `stays` | Check-in'de oda OCCUPIED, check-out'ta CLEANING olur ve temizlik işi açılır |
| `tr_cleaning_tasks_room_status` | `cleaning_tasks` | Temizlik bitince odayı AVAILABLE yapar |
| `tr_reservations_audit` **(ödev 3)** | `reservations` | Her değişikliği `audit_logs`'a yazar |
| `tr_payments_audit` **(ödev 3)** | `payments` | Her ödeme ve iadeyi `audit_logs`'a yazar |
| `tr_payments_validate` | `payments` | Ödeme satırının değiştirilmesini ve tahsilatı aşan iadeyi engeller |
| `tr_rooms_validate` | `rooms` | Aynı otelde aynı oda numarasını engeller |
| `tr_season_prices_validate` | `season_prices` | Aynı oda tipinde çakışan aktif sezonu engeller |

Çakışma trigger'ının özü (`V003`, kısaltılmış):

```sql
IF EXISTS (
    SELECT 1
    FROM inserted AS i
    JOIN dbo.calendar_dates AS c
         ON c.calendar_date >= i.check_in_date AND c.calendar_date < i.check_out_date
    JOIN dbo.room_night_locks AS l WITH (UPDLOCK, HOLDLOCK)
         ON l.room_id = i.room_id AND l.night_date = c.calendar_date
        AND l.reservation_id <> i.id
    WHERE i.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED'))
    THROW 51001, N'Oda bu tarihlerde dolu', 1;
```

- Aralık `[giriş, çıkış)` olduğundan bir misafirin çıkış günü, diğerinin giriş günü olabilir.
- Trigger satır başına değil komut başına çalışır. Kod bu yüzden `inserted` üzerinde küme halinde yazıldı; tek komutla eklenen iki çakışan rezervasyon da yakalanır.

İşlem logu trigger'ının ürettiği gerçek bir kayıt (check-out sonrası):

| Tablo | İşlem | Önce | Sonra | Kaynak |
| --- | --- | --- | --- | --- |
| `reservations` #125 | UPDATE | `{"status":"CHECKED_IN","room_id":79,...}` | `{"status":"COMPLETED","room_id":79,...}` | API, kullanıcı 308 |

Log aynı transaction içinde yazılır; işlem geri alınırsa logu da geri alınır. Kimlik no, telefon ve e-posta
gibi kişisel veriler loga kopyalanmaz.

### 4.2 Stored procedure'ler (13)

| Procedure | Ne yapar |
| --- | --- |
| `usp_find_available_rooms` **(ödev 1)** | Tarih, oda tipi ve kişi sayısına göre boş odalar ve toplam tutar |
| `usp_calculate_stay_total` **(ödev 2)** | Oda (sezon fiyatları) + ek hizmet + ek ücret, ödenen ve kalan |
| `usp_report_monthly` **(ödev 3)** | 12 ayın doluluk oranı, net tahsilatı ve konaklama geliri |
| `usp_report_period` | Dönem özeti, oda tipine göre tahsilat, en çok satan hizmetler |
| `usp_create_reservation_hold` | Uygun odayı seçer, 30 dakikalık PENDING rezervasyon ve gece fiyatlarını yazar |
| `usp_pay_reservation` | Tek veya bölünmüş demo ödeme, onay ve e-posta kuyruğu |
| `usp_cancel_reservation` | Girişe en az 24 saat varsa %50 iade; bölünmüş ödemeye orantılı dağıtır |
| `usp_expire_reservations` | Süresi dolan blokajları EXPIRED yapar (dakikada bir) |
| `usp_mark_no_show` | Girişin ertesi günü 14.00'ten sonra gelmeyen misafiri işaretler |
| `usp_check_in` | Ödenmiş rezervasyonu konaklamaya çevirir |
| `usp_add_stay_service` | Konaklama hesabına ek hizmet ekler |
| `usp_void_stay_service` | Yanlış hizmeti silmeden, gerekçesiyle iptal eder |
| `usp_check_out` **(transaction)** | Bölüm 5 |

Ödeme, iptal, check-in ve check-out aynı kalıbı izler: `SET XACT_ABORT ON`, `TRY/CATCH`, rezervasyon bazında
`sp_getapplock`, durumun `UPDLOCK` ile okunması, yetki kontrolü, yazmalar ve `COMMIT`.

### 4.3 Fonksiyonlar (8)

| Fonksiyon | Görev |
| --- | --- |
| `fn_night_prices` | Bir aralıktaki her gecenin fiyatı: sezon varsa sezon fiyatı, yoksa temel fiyat |
| `fn_stay_bill` | Konaklama hesabının tek formülü; ekran ve check-out aynı sonucu görür |
| `fn_actor_can_act` | Misafir kendi kaydında, resepsiyon kendi otelinde, yönetici her yerde yetkilidir |
| `fn_istanbul_now` | UTC saatini İstanbul saatine çevirir |
| `fn_report_period`, `fn_report_room_type_collection`, `fn_report_top_services` | Rapor hesapları |
| `fn_is_report_admin` | Rapor yetkisi |

### 4.4 View'lar (4)

| View | İçerik | Kullanıldığı yer |
| --- | --- | --- |
| `vw_today_arrivals_departures` **(ödev 1)** | Bugün giriş ve çıkış yapacak misafirler | Resepsiyon "Bugün" |
| `vw_room_operational_status` **(ödev 2)** | Oda bazında güncel durum ve son temizlik | Resepsiyon oda panosu |
| `vw_reservation_balance` | Rezervasyonun toplamı, ödeneni ve kalanı | Rezervasyon ayrıntısı |
| `vw_cleaning_durations` | Temizliğin bekleme ve çalışma süresi | Yalnız SQL ile raporlama |

### 4.5 E-posta bildirimi (ek puan)

`usp_pay_reservation`, onayla aynı transaction'da `email_outbox`'a bir satır yazar. Backend'deki
`EmailOutboxJob` bu kuyruğu dakikada bir işler ve en fazla 3 kez dener. E-posta sunucusu yanıt vermese
bile rezervasyon onayı geri alınmaz. Gönderim `MAIL_ENABLED=true` ve bir uygulama şifresi ile açılır.

## 5. Transaction ve ROLLBACK

`usp_check_out` aşağıdaki adımları **tek transaction'da** yapar:

1. Rezervasyonu ve konaklamayı kilitler, yetkiyi ve durumu kontrol eder.
2. İstenmişse geç çıkış ücretini (son gece fiyatı × 2) ekler.
3. Kalan bakiyeyi `fn_stay_bill` ile sunucuda hesaplar.
4. Ödeme parçalarının toplamı bakiyeye tam eşitse ödemeyi yazar, değilse 51004 atar.
5. Çıkış zamanını yazar; trigger odayı CLEANING yapar ve temizlik işi açar.
6. Rezervasyonu COMPLETED yapar, kullanılmayan gecelerin kilitlerini boşaltır.

```sql
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    -- kontroller, hesap, ödeme, çıkış zamanı, COMPLETED
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;   -- hatayı numarasıyla backend'e ilet
END CATCH
```

**ROLLBACK kanıtı.** `tests/10_check_out_and_rollback.sql`, bazı yazmalar yapıldıktan **sonra** geçici bir
trigger ile hata ürettirir ve durumu karşılaştırır. 27 Aralık çalıştırmasının çıktısı:

| | Ödeme | Toplam | İşlem | Ek ücret | Açık konaklama | Rezervasyon | Oda | Temizlik işi | Kilit |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Önce | 1 | 2000.00 | 1 | 0 | 1 | CHECKED_IN | OCCUPIED | 0 | 2 |
| Sonra | 1 | 2000.00 | 1 | 0 | 1 | CHECKED_IN | OCCUPIED | 0 | 2 |

Postman'ın 04 klasörü aynı kuralı API üzerinden gösterir: yanlış tutarla check-out 400 döner; konaklama,
rezervasyon, hesap ve oda değişmeden kalır.

## 6. Eşzamanlılık ve çakışma önleme

İki kişi son odayı aynı anda almaya çalışırsa üç katman devreye girer:

1. `usp_create_reservation_hold`, oda tipi için `sp_getapplock` ile sıra oluşturur ve odayı `UPDLOCK, HOLDLOCK` ile seçer.
2. `tr_reservations_inventory`, çakışmayı anlaşılır bir hatayla (51001) reddeder.
3. `room_night_locks` birincil anahtarı `(room_id, night_date)`, önceki iki katman atlansa bile ikinci kaydı engeller.

**Deneme.** Sivas otelinin 4 suit odası için aynı iki geceye 12 ayrı bağlantıdan eşzamanlı istek gönderildi:

| Eşzamanlı istek | Başarılı | 51001 "boş oda yok" | Aynı oda-gece için ikinci kilit |
| --- | --- | --- | --- |
| 12 | 4 | 8 | 0 |

"Öde" düğmesine iki kez basılması da ikinci tahsilat üretmez: `UNIQUE (reservation_id, operation_type)` kısıtı
aynı işlemin tekrarını engeller, procedure ilk sonucu döndürür. Yönetici formlarında aynı kaydı iki kişinin
düzenlemesi `row_version` ile yakalanır (409 VERSION_CONFLICT).

## 7. Önemli sorgular

### 7.1 Boş oda arama ve sezon fiyatı

```sql
EXEC dbo.usp_find_available_rooms
     @HotelId = 1, @RoomTypeId = 3,                     -- İstanbul, suit
     @CheckInDate = '2027-05-30', @CheckOutDate = '2027-06-02', @PartySize = 2;
```

| room_number | nights | total_room_amount |
| --- | --- | --- |
| 301 | 3 | 21760.00 |
| 302 | 3 | 21760.00 |
| 303 | 3 | 21760.00 |
| 304 | 3 | 21760.00 |

30 ve 31 Mayıs geceleri temel fiyattan (6.400), 1 Haziran gecesi "Yaz 2027" sezonundan (8.960) hesaplanır:
6.400 + 6.400 + 8.960 = **21.760 TL**. Ödevdeki "her gece kendi sezon fiyatıyla" kuralı budur.

### 7.2 Gece fiyatı (`fn_night_prices`)

```sql
SELECT c.calendar_date                          AS night_date,
       COALESCE(s.nightly_price, rt.base_price) AS unit_price,
       s.id                                     AS season_price_id
FROM dbo.calendar_dates AS c
JOIN dbo.room_types     AS rt ON rt.id = @RoomTypeId
OUTER APPLY (SELECT TOP 1 sp.id, sp.nightly_price
             FROM dbo.season_prices AS sp
             WHERE sp.room_type_id = rt.id AND sp.is_active = 1
               AND sp.start_date <= c.calendar_date AND c.calendar_date < sp.end_date
             ORDER BY sp.id) AS s
WHERE c.calendar_date >= @CheckInDate AND c.calendar_date < @CheckOutDate;
```

### 7.3 Çok tablolu JOIN, gruplama ve HAVING

En az 25 tamamlanmış rezervasyonu olan oda tiplerinin oda geliri:

```sql
SELECT h.city, rt.name, COUNT(DISTINCT r.id) AS rezervasyon, SUM(n.unit_price) AS oda_geliri
FROM dbo.hotels h
JOIN dbo.room_types rt        ON rt.hotel_id = h.id
JOIN dbo.rooms rm             ON rm.room_type_id = rt.id
JOIN dbo.reservations r       ON r.room_id = rm.id
JOIN dbo.reservation_nights n ON n.reservation_id = r.id
WHERE r.status = 'COMPLETED'
GROUP BY h.city, rt.name
HAVING COUNT(DISTINCT r.id) >= 25
ORDER BY oda_geliri DESC;
```

| Şehir | Oda tipi | Rezervasyon | Oda geliri (TL) |
| --- | --- | --- | --- |
| İstanbul | Deluxe Oda | 29 | 321.792 |
| İstanbul | Standart Oda | 46 | 313.440 |
| Ankara | Standart Oda | 48 | 262.800 |
| Ankara | Deluxe Oda | 28 | 228.096 |

(Sorgu 8 satır döndürür, ilk 4'ü gösterildi.)

### 7.4 Aylık doluluk ve gelir raporu

`EXEC dbo.usp_report_monthly @ActorUserId = <yönetici>, @HotelId = NULL, @Year = 2026` sonucunun veri olan ayları:

| Ay | Kapasite (oda-gece) | Dolu | Doluluk | Net tahsilat (TL) | Konaklama geliri (TL) |
| --- | --- | --- | --- | --- | --- |
| Ekim | 2.480 | 95 | %3,83 | 1.102.045 | 67.715 |
| Kasım | 2.400 | 522 | %21,75 | 2.059.565 | 1.771.625 |
| Aralık | 2.480 | 543 | %21,90 | 3.560.033 | 1.626.193 |

Net tahsilat paranın alındığı günü, konaklama geliri ise check-out tarihini esas alır. Ön ödemeler nedeniyle
iki tutar aynı ayda farklı çıkar. Örnek veri yaklaşık son 60 günü kapsadığından önceki aylar sıfırdır.

**JOIN çarpılması sorunu.** Bir konaklamanın 3 hizmeti ve 2 ödemesi tek JOIN'de toplansa 6 satır oluşur ve
tutarlar katlanır. `fn_stay_bill` ve raporlar her toplamı ayrı bir `CROSS APPLY` veya CTE'de hesaplar.

## 8. Performans ve indeksleme

`V010` ile 14 performans indeksi tanımlandı. Ödevin saydığı sütunların indeksleri:

| Sütun | İndeks |
| --- | --- |
| Rezervasyon tarihleri | `IX_reservations_room_dates`, `IX_reservations_check_in` |
| Oda numarası | `IX_rooms_number` |
| Misafir e-postası | `IX_guests_email` |

Ölçüm, asıl veriye dokunmamak için ayrı `AnadoluHotelsBenchmark` veritabanında **60.000 rezervasyonla** yapıldı.

**Okunan sayfa (tek sorgu, `SET STATISTICS IO ON`)**

| Sorgu | İndekssiz | İndeksli | Plan |
| --- | --- | --- | --- |
| Q1: odanın tarih aralığında doluluğu | 521 | 3 | Clustered Index Scan → Index Seek |
| Q2: misafirin son 20 rezervasyonu | 521 | 2 | Scan + Sort → Index Seek |

**Süre (1.000 sorgunun toplamı, 5 turun medyanı)**

| Sorgu | İndekssiz | İndeksli | Fark |
| --- | --- | --- | --- |
| Q1 | 4.083 ms | 16,4 ms | yaklaşık 249 kat |
| Q2 | 3.475 ms | 12,2 ms | yaklaşık 284 kat |

Tek sorgu 4 milisaniye civarında sürdüğü ve sunucu saatinin çözünürlüğü sınırlı olduğu için süre 1.000
tekrarla ölçüldü; her tekrarda farklı oda veya misafir arandı. "İndekssiz" ölçümde `WITH (INDEX(1))` ipucuyla
sorgu tabloyu baştan sona taramaya zorlandı. Süreler makineye göre değişir, okunan sayfa sayısı değişmez.

```sql
-- Q1. İndekssiz ölçümde tablo adından sonra WITH (INDEX(1)) eklendi.
SELECT COUNT(*) FROM dbo.bench_reservations
WHERE room_id = @oda AND check_in_date < '2027-06-05' AND check_out_date > '2027-06-01'
  AND status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN', 'COMPLETED');
```

İndeksin bedeli, her `INSERT` ve `UPDATE`'te onun da güncellenmesidir. Bu yüzden yalnızca kullanılan sorgular
için indeks eklendi. Okuma ölçümü her PR'da CI'da yinelenir. Tam liste: [index-benchmark.md](index-benchmark.md).

## 9. Migration'lar ve örnek veri

Şema elle değil, sırayla çalışan sürüm dosyalarıyla kurulur. `scripts/migrate.py` her dosyayı tek transaction'da
uygular ve `schema_migrations`'a yazar; uygulanmış dosyayı bir daha çalıştırmaz.

| Sürüm | İçerik |
| --- | --- |
| `bootstrap.sql` | Veritabanı (`Turkish_CI_AS`, uyumluluk 160) ve `schema_migrations` |
| `V001__catalog` | 12 katalog tablosu ve takvim |
| `V002__transactions` | 12 işlem tablosu |
| `V003__reservation_inventory` | Çakışma trigger'ı |
| `V004__audit_and_validation` | Log ve doğrulama trigger'ları (5) |
| `V005__availability_and_hold` | Boş oda arama, rezervasyon açma, gece fiyatı, yetki |
| `V006__payment_cancel_expire` | Ödeme, iptal, süre dolumu, no-show |
| `V007__check_in_and_services` | Check-in, oda durumu trigger'ı, ek hizmetler |
| `V008__check_out` | Hesap, check-out transaction'ı, temizlik trigger'ı |
| `V009__reporting_views` | 4 view, rapor fonksiyonları ve procedure'leri |
| `V010__performance_indexes` | 14 indeks |

Hepsini tek dosyada isteyenler için: [`anadolu_hotels_tam_kurulum.sql`](../database/anadolu_hotels_tam_kurulum.sql).

**Örnek veri** (`database/seed/`), kurulumdan hemen sonra:

| Kayıt | Sayı | | Kayıt | Sayı |
| --- | --- | --- | --- | --- |
| Otel | 4 | | Rezervasyon | 800 |
| Oda tipi | 12 | | Rezervasyon gecesi | 2.400 |
| Oda | 80 | | Konaklama | 405 |
| Sezon fiyatı | 60 | | Ödeme satırı | 988 |
| Misafir | 200 | | Konaklama hizmeti | 278 |
| Personel | 21 | | Temizlik kaydı | 381 |
| Ek hizmet | 16 | | İşlem logu | 3.822 |

Rezervasyon durumları: 381 tamamlandı, 282 onaylı, 49 gelmedi, 28 iptal, 24 konaklıyor, 20 beklemede, 16 süresi
doldu. Veri yüklenirken trigger'lar açıktır; her rezervasyon PENDING başlar ve kurallı geçişlerle ilerler.
Bütün kişi bilgileri sentetiktir.

## 10. Backend ve güvenlik

### 10.1 REST API

58 uç nokta vardır: 26 GET, 20 POST, 7 PUT, 5 DELETE. Tam liste çalışan uygulamada `/swagger-ui.html` adresindedir.

| Grup (`/api/v1` altında) | Örnek uç noktalar | Kim |
| --- | --- | --- |
| Genel | `GET /hotels`, `GET /availability`, `POST /auth/login`, `POST /auth/register` | Herkes |
| Rezervasyon | `POST /reservations`, `POST /reservations/{id}/demo-payment`, `POST /reservations/{id}/cancel` | Giriş yapmış, yetkili kullanıcı |
| Misafir | `GET /me/reservations` | Misafir |
| Resepsiyon | `GET /reception/events`, `POST /reception/reservations/{id}/check-in`, `POST /reception/stays/{id}/check-out` | Resepsiyon, yönetici |
| Yönetici | `GET/POST/PUT/DELETE /admin/...`, `GET /admin/reports/monthly`, `GET /admin/audit-logs` | Yönetici |

13 procedure'ün hepsi `ProcedureExecutor` üzerinden çağrılır. Bu sınıf işlemi yapan kullanıcıyı
`SESSION_CONTEXT`'e yazar; log trigger'ları "kim yaptı" bilgisini buradan okur.

### 10.2 Veritabanı hatalarının HTTP karşılığı

| SQL hatası | HTTP | Kod |
| --- | --- | --- |
| 51001 | 409 | ROOM_UNAVAILABLE |
| 51002 | 410 | HOLD_EXPIRED |
| 51003 | 409 | INVALID_STATUS |
| 51004 | 400 | PAYMENT_AMOUNT_MISMATCH |
| 51005 | 400 | CAPACITY_EXCEEDED |
| 51006 | 409 | SEASON_OVERLAP |
| 51007 | 403 | FORBIDDEN |
| 51010 | 400 | VALIDATION_ERROR |
| 547 (kullanılan kaydı silme) | 409 | IN_USE |

### 10.3 Güvenlik

- Parolalar BCrypt ile saklanır. Oturum, 60 dakika geçerli HS256 imzalı JWT ile yürür; imzası, rolü veya algoritması kurcalanmış token 401 alır.
- Yetki iki düzeydedir: adres bazında rol (`SecurityConfig`) ve kayıt bazında sahiplik (`fn_actor_can_act`). Misafir, başkasının rezervasyonunu 404 olarak görür.
- Backend veritabanına `sa` ile değil, yalnız okuma, yazma ve procedure çalıştırma yetkisi olan `otel_app` ile bağlanır.
- Bütün sorgular parametrelidir. Parola ve anahtarlar depoda değil, sunucudaki `.env` dosyasındadır.

## 11. Frontend

React uygulaması bütün verisini API'den alır. Tutarları kendisi hesaplamaz, veritabanının döndürdüğü değeri gösterir.

| Rol | Ekranlar |
| --- | --- |
| Herkes | Ana sayfa, otel ayrıntısı, müsaitlik arama, kayıt, giriş |
| Misafir | Rezervasyonlarım (yaklaşan ve geçmiş), rezervasyon ayrıntısı, ödeme, iptal, kalacak kişiler |
| Resepsiyon | Bugün, rezervasyon arama, check-in, hesap, ek hizmet, check-out, no-show, oda panosu, temizlik |
| Yönetici | Grafikli raporlar, katalog (ekle, düzenle, sil), personel, işlem geçmişi |

Görüntüler örnek veriyle yerel kurulumdan alındı. Görüntülerden önce Postman senaryoları da
çalıştığı için Aralık tutarları bölüm 7.4'teki tablodan biraz farklıdır.

**Misafir: 30 dakikalık sayaç ve bölünebilir ödeme**

![Misafir ödeme ekranı](images/ekranlar/misafir-odeme.png)

**Resepsiyon: oda panosu** (`vw_room_operational_status`)

![Oda panosu](images/ekranlar/resepsiyon-oda-panosu.png)

**Resepsiyon: konaklama hesabı** (`usp_calculate_stay_total`)

![Konaklama hesabı](images/ekranlar/resepsiyon-hesap.png)

**Yönetici: doluluk ve gelir raporu** (`usp_report_period`, `usp_report_monthly`)

![Yönetici raporları](images/ekranlar/yonetici-raporlar.png)

**Yönetici: işlem geçmişi** (trigger'ların yazdığı `audit_logs`)

![İşlem geçmişi](images/ekranlar/yonetici-islem-gecmisi.png)

## 12. Test

27 Aralık 2026'da `main` sürümüyle yapılan çalıştırmanın sonucu:

| Katman | Araç | Sonuç |
| --- | --- | --- |
| Veritabanı | Gerçek SQL Server 2022 | 14 test dosyasının 14'ü geçti |
| Backend | JUnit 5, Mockito | 119 testin 119'u geçti |
| Uçtan uca API | Postman, newman | 41 istek tanımı (tekrarlarla 44 çağrı), 68 kontrolün 68'i geçti |
| İndeks | `migrate.py benchmark` | 521 → 3 ve 521 → 2 sayfa |

**Başlıca senaryolar**

| Senaryo | Beklenen | Kanıt |
| --- | --- | --- |
| Aynı odada kesişen tarih | Reddedilir, 51001 / 409 | `tests/04`, Postman 03 |
| Çıkış günü = sonraki giriş günü | Kabul edilir | `tests/04` |
| Sezon sınırını aşan konaklama | Her gece kendi fiyatıyla | `tests/06`, bölüm 7.1 |
| Fiyat sonradan değişirse | Eski rezervasyonun tutarı aynı | `tests/06` |
| Eksik veya fazla ödeme | 400, hiçbir şey yazılmaz | `tests/07`, Postman 03 |
| Aynı ödeme iki kez | Tek tahsilat | `tests/07`, Postman 03 |
| Hazır olmayan odaya check-in | Reddedilir, 51003 | `tests/09` |
| Check-out ortasında hata | Tüm adımlar geri alınır | `tests/10`, Postman 04 |
| Kurcalanmış JWT, yanlış rol | 401, 403 | Postman 02 |
| Kullanılan kaydı silme | 409 IN_USE | Postman 05 |

Her PR'da GitHub Actions bu katmanları, frontend derlemesini ve Docker imajını yeniden doğrular. Test
matrisinin tamamı: [test-report.md](test-report.md), koleksiyonun bütün istekleri: [Ek B](#ek-b-postman-koleksiyonu).

## 13. Kurulum ve çalıştırma

Gerekenler: Docker Desktop, Java 21, Node.js 24, Python 3.10+.

```bash
# 1) Depo ve ayarlar
git clone https://github.com/arslan468/Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi.git otel
cd otel
cp .env.example .env      # MSSQL_SA_PASSWORD, DB_PASSWORD, JWT_SECRET_BASE64, DEMO_PASSWORD doldurulur

# 2) Veritabanı ("healthy" görünene kadar bekleyin)
docker compose up -d sqlserver
docker compose ps
export MSSQL_PASSWORD="$(grep -E '^MSSQL_SA_PASSWORD=' .env | cut -d= -f2-)"
export DB_PASSWORD="$(grep -E '^DB_PASSWORD=' .env | cut -d= -f2-)"
export SQLCMD="docker exec -i -e SQLCMDPASSWORD otel-sql /opt/mssql-tools18/bin/sqlcmd"
python3 scripts/migrate.py all        # şema + örnek veri + SQL testleri
python3 scripts/migrate.py app-user   # az yetkili uygulama kullanıcısı

# 3) Backend: http://localhost:8080
cd backend
export DB_USER=otel_app
export JWT_SECRET_BASE64="$(grep -E '^JWT_SECRET_BASE64=' ../.env | cut -d= -f2-)"
export DEMO_PASSWORD="$(grep -E '^DEMO_PASSWORD=' ../.env | cut -d= -f2-)"
SPRING_PROFILES_ACTIVE=demo ./mvnw spring-boot:run

# 4) Frontend, ikinci bir terminalde depo kökünden: http://localhost:5173
cd frontend && npm ci && npm run dev
```

SQL Server ilk açılışta harf düzenini `Turkish_CI_AS` olarak ayarlar. Bu bitmeden `migrate.py` çalıştırılırsa
örnek veri "collation conflict" (Msg 468) hatası verir; bu yüzden `healthy` göründükten sonra
birkaç saniye daha bekleyin.

| Demo hesabı | Rol |
| --- | --- |
| `misafir@anadoluhotels.local` | Misafir |
| `resepsiyon.ist@anadoluhotels.local` (`.ank`, `.siv`, `.cnk`) | Resepsiyon |
| `yonetici@anadoluhotels.local` | Yönetici |

Hepsinin parolası `.env` dosyasındaki `DEMO_PASSWORD` değeridir. Ayrıntılı rehber: [setup.md](setup.md).

## 14. Canlı ortam

| Ne | Adres |
| --- | --- |
| Site | https://otel.mehmetalparslan.com.tr |
| API | https://otel-api.kazem-yapi.workers.dev |
| Sağlık kontrolü | https://otel-api.kazem-yapi.workers.dev/api/v1/health |
| Swagger | https://otel-api.kazem-yapi.workers.dev/swagger-ui.html |

- Backend, SQL Server ve `cloudflared`, `docker compose --profile tunnel up -d --build` ile birlikte başlar.
- Frontend derlenip Cloudflare Pages'e doğrudan yüklenir.
- Alan adının DNS'inde yalnızca `otel` için bir CNAME kaydı vardır.
- Veritabanı ekip bilgisayarında olduğundan, bilgisayar kapalı veya uykudayken site açılır ama API 502 döner. Sunumdan önce sağlık kontrolü adresine bakılmalıdır.

Yayına alma adımları ve yedekleme: [deploy.md](deploy.md).

## 15. Geliştirme süreci

Geliştirme 7 Aralık 2026'da başladı. Her iş konu adlı bir dalda yapıldı ve otomatik kontroller geçtikten sonra
pull request ile `main`'e alındı; 17 Aralık itibarıyla 19 pull request birleşti. Kararlar ve gerekçeleri:
[decisions.md](decisions.md).

## 16. Sonuç, sınırlar ve öneriler

Ödevin istediği bütün tablolar, trigger'lar, procedure'ler, view'lar, check-out transaction'ı ve indeksler
gerçek SQL Server üzerinde çalışır ve testlerle doğrulanır. Projeden çıkardığımız başlıca sonuçlar:

- **Kritik kural veritabanında olmalıdır.** Uygulamadaki "önce bak, sonra yaz" kontrolü iki eşzamanlı istekte yetmez; birincil anahtar ve kilit gerekir.
- **Transaction iş bütünlüğünü korur.** Check-out ortasında hata olduğunda ödeme, oda ve rezervasyon birlikte eski haline döner.
- **Doğru indeks, sorgunun okuduğu veriyi azaltır.** 60.000 satırda okunan sayfa 521'den 3'e indi.
- **3NF, fiyat geçmişini saklamaya engel değildir.** Anlaşılan fiyat, katalog fiyatından ayrı bir bilgidir.

**Sınırlar**

- Ödemeler demodur; gerçek tahsilat yapılmaz.
- Bir rezervasyon tek oda içindir.
- `otel_app` kullanıcısının tablolara doğrudan yazma yetkisi vardır. Trigger ve kısıtlar yine çalışır, ama yetki yalnız procedure'lerle sınırlandırılabilirdi.
- Canlı ortam tek bir bilgisayara bağlıdır.
- Frontend için otomatik bileşen testi ve sistem için yük testi yoktur.

**Öneriler:** gerçek ödeme sağlayıcısı, çok odalı rezervasyon, parola sıfırlama, veritabanının sürekli açık
bir sunucuya taşınması ve misafir değerlendirmeleri.

---

## Ek A: Veri sözlüğü

24 tablonun bütün sütunları, kurulu veritabanının sistem kataloğundan alındı. **PK** birincil anahtar, FK yabancı
anahtar, NULL boş bırakılabilir demektir; işaretsiz sütunlar zorunludur.

### Katalog tabloları (V001)

| Tablo | Sütunlar |
| --- | --- |
| `hotels` | `id` int (**PK**)<br>`code` varchar(10)<br>`name` nvarchar(120)<br>`city` nvarchar(60)<br>`address` nvarchar(300)<br>`phone` nvarchar(25)<br>`contact_email` nvarchar(254)<br>`description` nvarchar(2000)<br>`timezone` varchar(50)<br>`check_in_time` time(0)<br>`check_out_time` time(0)<br>`is_active` bit<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `amenities` | `id` int (**PK**)<br>`code` varchar(30)<br>`name` nvarchar(80)<br>`icon_key` varchar(40)<br>`is_active` bit |
| `hotel_amenities` | `hotel_id` int (**PK**, FK → hotels)<br>`amenity_id` int (**PK**, FK → amenities) |
| `room_types` | `id` int (**PK**)<br>`hotel_id` int (FK → hotels)<br>`code` varchar(20)<br>`name` nvarchar(80)<br>`capacity` tinyint<br>`description` nvarchar(1000)<br>`base_price` decimal(12,2)<br>`is_active` bit<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `rooms` | `id` int (**PK**)<br>`room_type_id` int (FK → room_types)<br>`room_number` varchar(10)<br>`floor_number` smallint<br>`opened_on` date<br>`status` varchar(20)<br>`is_active` bit<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `season_prices` | `id` int (**PK**)<br>`room_type_id` int (FK → room_types)<br>`name` nvarchar(80)<br>`start_date` date<br>`end_date` date<br>`nightly_price` decimal(12,2)<br>`is_active` bit<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `guests` | `id` int (**PK**)<br>`first_name` nvarchar(80)<br>`last_name` nvarchar(80)<br>`document_type` varchar(15)<br>`document_country` char(2)<br>`document_number` nvarchar(30)<br>`birth_date` date<br>`phone` nvarchar(25) (NULL)<br>`email` nvarchar(254) (NULL)<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `staff` | `id` int (**PK**)<br>`hotel_id` int (FK → hotels, NULL)<br>`first_name` nvarchar(80)<br>`last_name` nvarchar(80)<br>`job_title` varchar(20)<br>`phone` nvarchar(25) (NULL)<br>`hire_date` date<br>`is_active` bit<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `users` | `id` int (**PK**)<br>`email` nvarchar(254)<br>`password_hash` varchar(255)<br>`role` varchar(20)<br>`guest_id` int (FK → guests, NULL)<br>`staff_id` int (FK → staff, NULL)<br>`is_active` bit<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `extra_services` | `id` int (**PK**)<br>`hotel_id` int (FK → hotels)<br>`code` varchar(30)<br>`name` nvarchar(80)<br>`unit_price` decimal(12,2)<br>`is_active` bit<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `payment_methods` | `id` int (**PK**)<br>`code` varchar(30)<br>`name` nvarchar(80)<br>`is_active` bit |
| `calendar_dates` | `calendar_date` date (**PK**) |

### İşlem tabloları (V002)

| Tablo | Sütunlar |
| --- | --- |
| `reservations` | `id` int (**PK**)<br>`reservation_code` varchar(20)<br>`booker_guest_id` int (FK → guests)<br>`room_id` int (FK → rooms)<br>`check_in_date` date<br>`check_out_date` date<br>`party_size` tinyint<br>`status` varchar(20)<br>`hold_expires_at` datetime2(3)<br>`confirmed_at` datetime2(3) (NULL)<br>`cancelled_at` datetime2(3) (NULL)<br>`cancellation_reason` nvarchar(300) (NULL)<br>`created_by_user_id` int (FK → users)<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `reservation_guests` | `reservation_id` int (**PK**, FK → reservations)<br>`guest_id` int (**PK**, FK → guests)<br>`position` tinyint |
| `reservation_nights` | `reservation_id` int (**PK**, FK → reservations)<br>`night_date` date (**PK**, FK → calendar_dates)<br>`unit_price` decimal(12,2)<br>`season_price_id` int (FK → season_prices, NULL) |
| `room_night_locks` | `room_id` int (**PK**, FK → rooms)<br>`night_date` date (**PK**, FK → calendar_dates)<br>`reservation_id` int (FK → reservations) |
| `stays` | `id` int (**PK**)<br>`reservation_id` int (FK → reservations)<br>`actual_check_in_at` datetime2(3)<br>`actual_check_out_at` datetime2(3) (NULL)<br>`check_in_staff_id` int (FK → staff)<br>`check_out_staff_id` int (FK → staff, NULL)<br>`created_at` datetime2(3)<br>`row_version` rowversion |
| `stay_services` | `id` int (**PK**)<br>`stay_id` int (FK → stays)<br>`extra_service_id` int (FK → extra_services)<br>`quantity` int<br>`unit_price` decimal(12,2)<br>`served_at` datetime2(3)<br>`added_by_staff_id` int (FK → staff)<br>`status` varchar(10)<br>`void_reason` nvarchar(300) (NULL)<br>`voided_by_staff_id` int (FK → staff, NULL)<br>`voided_at` datetime2(3) (NULL)<br>`row_version` rowversion |
| `stay_adjustments` | `id` int (**PK**)<br>`stay_id` int (FK → stays)<br>`code` varchar(20)<br>`amount` decimal(12,2)<br>`description` nvarchar(200)<br>`created_by_staff_id` int (FK → staff)<br>`created_at` datetime2(3) |
| `payment_operations` | `id` int (**PK**)<br>`reservation_id` int (FK → reservations)<br>`operation_type` varchar(20)<br>`created_at` datetime2(3) |
| `payments` | `id` int (**PK**)<br>`operation_id` int (FK → payment_operations)<br>`stay_id` int (FK → stays, NULL)<br>`payment_method_id` int (FK → payment_methods)<br>`entry_type` varchar(10)<br>`amount` decimal(12,2)<br>`original_payment_id` int (FK → payments, NULL)<br>`received_by_staff_id` int (FK → staff, NULL)<br>`created_at` datetime2(3)<br>`is_demo` bit |
| `cleaning_tasks` | `id` int (**PK**)<br>`room_id` int (FK → rooms)<br>`assigned_staff_id` int (FK → staff, NULL)<br>`created_by_staff_id` int (FK → staff)<br>`status` varchar(15)<br>`notes` nvarchar(300) (NULL)<br>`created_at` datetime2(3)<br>`started_at` datetime2(3) (NULL)<br>`completed_at` datetime2(3) (NULL)<br>`row_version` rowversion |
| `audit_logs` | `id` int (**PK**)<br>`table_name` varchar(50)<br>`record_id` int<br>`action` varchar(10)<br>`old_values` nvarchar(max) (NULL)<br>`new_values` nvarchar(max) (NULL)<br>`actor_user_id` int (FK → users, NULL)<br>`source` varchar(20)<br>`occurred_at` datetime2(3) |
| `email_outbox` | `id` int (**PK**)<br>`reservation_id` int (FK → reservations)<br>`event_type` varchar(30)<br>`recipient_email` nvarchar(254)<br>`status` varchar(15)<br>`attempts` tinyint<br>`next_attempt_at` datetime2(3)<br>`claimed_at` datetime2(3) (NULL)<br>`sent_at` datetime2(3) (NULL)<br>`last_error` nvarchar(500) (NULL)<br>`created_at` datetime2(3) |

## Ek B: Postman koleksiyonu

Koleksiyon 5 klasörde 41 istek içerir ve yukarıdan aşağı sırayla çalışır; sonraki istekler öncekilerin kaydettiği
token ve kimlikleri kullanır. Hata beklenen isteklerde beklenen HTTP kodu istek adında yazar. Dosya:
[`anadolu-hotels.postman_collection.json`](../postman/anadolu-hotels.postman_collection.json), çalıştırma:
[postman/README.md](../postman/README.md). Aynı API'nin Swagger arayüzü `/swagger-ui.html` adresindedir.

### 01 Sağlık ve giriş

| No | İstek | Yöntem | Adres (`/api/v1` altında) |
| --- | --- | --- | --- |
| 1 | Health | GET | `/health` |
| 2 | Misafir girişi | POST | `/auth/login` |
| 3 | Resepsiyon (İstanbul) girişi | POST | `/auth/login` |
| 4 | Yönetici girişi | POST | `/auth/login` |
| 5 | Yeni misafir kaydı | POST | `/auth/register` |

### 02 Yetki - 401, 403 ve JWT kurcalama

| No | İstek | Yöntem | Adres (`/api/v1` altında) |
| --- | --- | --- | --- |
| 6 | Token yok → 401 | GET | `/me/reservations` |
| 7 | Kurcalanmış JWT: imza değişti → 401 | GET | `/me/reservations` |
| 8 | Kurcalanmış JWT: rol ADMIN yapıldı → 401 | GET | `/admin/reports/monthly` |
| 9 | Kurcalanmış JWT: alg=none → 401 | GET | `/me/reservations` |
| 10 | Misafir → yönetici raporu: 403 | GET | `/admin/reports/monthly` |
| 11 | Misafir → resepsiyon oda panosu: 403 | GET | `/reception/rooms` |
| 12 | Resepsiyon → personel listesi: 403 | GET | `/admin/staff` |
| 13 | Kontrol: geçerli token → 200 | GET | `/auth/me` |

### 03 Rezervasyon, ödeme ve 409 çakışma

| No | İstek | Yöntem | Adres (`/api/v1` altında) |
| --- | --- | --- | --- |
| 14 | Oteller → İstanbul | GET | `/hotels` |
| 15 | Oda tipleri → Suit | GET | `/hotels/{hotelId}/room-types` |
| 16 | Müsaitlik araması | GET | `/availability` |
| 17 | Rezervasyon (30 dk blokaj) | POST | `/reservations` |
| 18 | Ödeme YANLIŞ tutar → 400 ve ROLLBACK | POST | `/reservations/{reservationId}/demo-payment` |
| 19 | Kanıt: rezervasyon hâlâ PENDING, ödeme yok | GET | `/reservations/{reservationId}` |
| 20 | Ödeme doğru tutar → CONFIRMED | POST | `/reservations/{reservationId}/demo-payment` |
| 21 | Aynı ödeme tekrar (idempotent) | POST | `/reservations/{reservationId}/demo-payment` |
| 22 | Odalar dolana kadar blokaj → 409 | POST | `/reservations` |
| 23 | Kanıt: Suit için boş oda kalmadı | GET | `/availability` |

### 04 Check-out ROLLBACK

| No | İstek | Yöntem | Adres (`/api/v1` altında) |
| --- | --- | --- | --- |
| 24 | Açık konaklama bul (CHECKED_IN) | GET | `/reception/reservations` |
| 25 | Konaklama kaydı | GET | `/reception/reservations/{stayReservationId}/stay` |
| 26 | Hesap (bakiye) | GET | `/reception/stays/{stayId}/bill` |
| 27 | Check-out YANLIŞ tutar → 400 | POST | `/reception/stays/{stayId}/check-out` |
| 28 | Kanıt 1: konaklama hâlâ açık | GET | `/reception/reservations/{stayReservationId}/stay` |
| 29 | Kanıt 2: rezervasyon hâlâ CHECKED_IN | GET | `/reservations/{stayReservationId}` |
| 30 | Kanıt 3: hesap aynı | GET | `/reception/stays/{stayId}/bill` |
| 31 | Kanıt 4: oda hâlâ OCCUPIED | GET | `/reception/rooms` |
| 32 | (İsteğe bağlı) Doğru tutarla check-out | POST | `/reception/stays/{stayId}/check-out` |

### 05 Yönetici silme (DELETE)

| No | İstek | Yöntem | Adres (`/api/v1` altında) |
| --- | --- | --- | --- |
| 33 | Deneme sezonu oluştur (201) | POST | `/admin/season-prices` |
| 34 | Eski version ile sil → 409 | DELETE | `/admin/season-prices/{tempSeasonId}` |
| 35 | Doğru version ile sil → 204 | DELETE | `/admin/season-prices/{tempSeasonId}` |
| 36 | Tekrar sil → 404 | DELETE | `/admin/season-prices/{tempSeasonId}` |
| 37 | Deneme odası oluştur (201) | POST | `/admin/rooms` |
| 38 | Kullanılmamış odayı sil → 204 | DELETE | `/admin/rooms/{tempRoomId}` |
| 39 | Suit oda tipinin version'ı | GET | `/admin/hotels/{hotelId}/room-types` |
| 40 | Kullanılan oda tipini sil → 409 IN_USE | DELETE | `/admin/room-types/{roomTypeId}` |
| 41 | Resepsiyonist silemez → 403 | DELETE | `/admin/room-types/{roomTypeId}` |
