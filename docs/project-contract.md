# Anadolu Hotels — Otel Rezervasyon ve Konaklama Yönetim Sistemi

**Teknik sözleşme ve çalışma planı · Sürüm 1.0 · 6 Kasım 2026**

Ekip: Mehmet Alp Arslan ve Efe. Başlangıç: 7 Kasım 2026\. Teslim: 1 Aralık 2026\. 14–20 Kasım tamamen vize arasıdır. Bu belge, verilen ders yönergesi ve ekipçe kararlaştırılan iş kuralları esas alınarak hazırlanmıştır. Bir uygulama veya tamamlanmış test raporu değildir; oluşturulacak dosyaları, davranışları ve kabul koşullarını tarif eder.

## 1\. Bu plan nasıl kullanılacak?

İlk gün belgeyi birlikte okuyun. Kod üretirken aşağıdaki tablo/sütun adlarını ve JSON alanlarını aynen kullanın. Bir adın değiştirilmesi gerekiyorsa önce bu sözleşmeyi değiştirin, sonra SQL, Java ve frontend'i aynı pull request içinde uyarlayın. Bir tarafın kendi başına `guestId` yerine `customerId` kullanması kabul edilmez.

Her iş günü: güncel `main` → kişisel branch'i güncelleme → yalnızca atanmış dosyalar → kontroller → commit → push → pull request → diğer kişinin kısa incelemesi → `main`e merge. Sonraki kişi önce yeni `main`i kendi branch'ine alır. SQL dosyasını çekmek yerel veritabanını güncellemez; yeni migration ayrıca çalıştırılır.

**Gerçek zaman bütçesi:** 12 oturum × 2–3 saat \= ekip toplamı 24–36 saat; kişi başı 12–18 saat. Planın hedefi 30 saattir. Sıfır deneyimle bütün sistemi elle sıfırdan yazmak bu süreye sığmayabilir. AI ile küçük iskeletler üretip her birini doğrulayarak ilerleme varsayılmıştır. Frontend AI tarafından üretilecek; SQL ve backend'deki kuralları ikiniz de açıklayabilecek düzeyde öğrenmelisiniz. Takvim bir süre garantisi değildir. Zorunlu çekirdek yetişmeden ek özellik cilalanmaz; ek özelliklerin durumu teslim tablosunda dürüstçe belirtilir.

## 2\. Kesin kapsam

Tek Spring Boot uygulaması, tek React uygulaması, her geliştiricide ayrı MSSQL veritabanı. Dört otel aynı veritabanındaki `hotels` kayıtlarıdır; dört ayrı proje oluşturulmaz.

| Otel kodu | Görünen ad | Şehir | Başlangıç oda dağılımı |
| :---- | :---- | :---- | :---- |
| IST | Anadolu İstanbul | İstanbul | 10 standart, 6 deluxe, 4 suit |
| ANK | Anadolu Ankara | Ankara | 10 standart, 6 deluxe, 4 suit |
| SIV | Anadolu Sivas | Sivas | 10 standart, 6 deluxe, 4 suit |
| CNK | Anadolu Çankırı | Çankırı | 10 standart, 6 deluxe, 4 suit |

Her otelde en az 20 oda, o otelde rezervasyonu bulunan 50 farklı sentetik misafir ve 200 rezervasyon bulunur. Veri üreticisi oteller arasında farklı misafirler kullanarak toplam 80 oda, en az 200 misafir ve 800 rezervasyon üretir. Bir rezervasyonda yalnızca bir oda bulunur. Çocuk/yetişkin için fiyat farkı veya ayrı sayaç yoktur; `partySize` toplam kişidir.

| Öncelik | Teslim kapsamı |
| :---- | :---- |
| P0 — ders çekirdeği | 3NF/ER; zorunlu tablolar; çakışma trigger'ı; oda durumu trigger'ı; rezervasyon ve ödeme logları; en az 3 procedure ve 2 view; transaction/rollback; indeks karşılaştırması; JWT; üç rol; misafir/resepsiyon/yönetici ekranları; test koleksiyonu, rapor, video |
| P1 — kararlaştırılmış ekler | Dört otel; 30 dakika blokaj; otomatik demo ödeme/onay; gecelik fiyat sabitleme; karışık ödeme yöntemleri; iptal/iade; temizlik görevlendirme |
| P2 — kararlaştırılmış ekler | Olanak/iletişim; yönetimden görsel değiştirme; Gmail bildirimi; rapor grafikleri; konaklama sonrası yorum/puan |

P1 ve P2 istenen nihai kapsamın parçasıdır. Öncelik, bir arıza halinde önce neyi düzelteceğinizi gösterir; özelliklerin kendiliğinden kapsamdan çıkarıldığı anlamına gelmez. Kupon, çoklu dil, gerçek ödeme entegrasyonu, e-posta doğrulama, şifre sıfırlama, PDF makbuz ve çok odalı rezervasyon bu sürümde bulunmaz.

## 3\. Teknoloji ve yerel kurulum sözleşmesi

| Bileşen | Karar |
| :---- | :---- |
| Java | JDK 21; IDE ve Maven aynı JDK'yı kullanır |
| Backend | Spring Boot 4.1.2, Maven Wrapper, Java, MVC monolit |
| Paket / artifact | `com.anadoluhotels` / `hotel-management` |
| SQL | SQL Server 2022, veritabanı `AnadoluHotels`, compatibility level 160 |
| Veri erişimi | Katalog CRUD için JPA; kritik süreçler ve raporlar için `JdbcTemplate` ile stored procedure / view |
| Güvenlik | Spring Security \+ OAuth2 Resource Server/Jose; JWT HS256, BCrypt; ayrıca JJWT bağımlılığı yok |
| API dokümanı | springdoc-openapi WebMVC UI 3.2.0; `/v3/api-docs` ve `/swagger-ui/index.html` |
| Frontend | React \+ TypeScript \+ Vite; React Router, Recharts, sade CSS; Node.js 24 LTS |
| Sürüm tekrarlanabilirliği | İlk oluşturulan `pom.xml`, Maven Wrapper ve `package-lock.json` depoya alınır. Diğer kişi `npm ci` kullanır. Proje ortasında ana sürüm yükseltmesi yok |
| Yerel adresler | Frontend `http://localhost:5173`, backend `http://localhost:8080`, API `/api/v1` |
| Görseller | Yerel `runtime/uploads`; veritabanında yalnızca dosya anahtarı ve açıklaması |
| E-posta | Spring Mail, Gmail SMTP 587 STARTTLS; yerelde varsayılan kapalı, gerçek gönderim testi ayrı açılır |
| Veritabanı oluşturma | Sürümlenmiş SQL migration'ları; Hibernate `ddl-auto=validate`, SQL üretme/güncelleme yetkisi yok |

Spring'in resmi sayfalarında kontrol edilen stabil Boot sürümü esas alınmıştır. Başlangıçta iki makinede de dependency çözümleme/build doğrulanır; örneklerin Boot 2/3 veya `javax` tabanlı eski kod olmamasına dikkat edilir. `jakarta.persistence` ve `jakarta.validation` kullanılır. Sürümler ilk çalışan kurulum commit'inden sonra sabit kalır.

### 3.1 Herkesin ilk kontrolü

Terminalde `java -version` ve `javac -version` çalıştırın. JDK 21 değilse IDE Project SDK ve `JAVA_HOME` ayarını 21'e getirin. Proje içindeki `./mvnw -v` (Windows: `./mvnw.cmd -v`) de aynı Java'yı göstermeli. Efe yalnızca SSMS kurulu olabilir: SSMS istemcidir; Database Engine'in çalıştığını aşağıdaki sorguyla ayrıca doğrulayın.

```sql
SELECT @@VERSION AS full_version,
       SERVERPROPERTY('ProductVersion') AS product_version,
       SERVERPROPERTY('Edition') AS edition;
SELECT name, compatibility_level FROM sys.databases;
```

SQL Server 2022'nin ana sürümü 16'dır. Farklı sürüm varsa geliştirme veritabanını 2022'ye standardize edin; mevcut başka veritabanlarını silmeyin. Bağlantı testi geçmeden backend işine başlamayın. İstemci olarak iki tarafta VS Code MSSQL eklentisi kullanılabilir; Efe ayrıca SSMS kullanabilir.

**Alp'in M4 ortamı:** Mevcut SQL Server 2022 Docker kurulumu önce gerçekten çalıştırılıp `SELECT @@VERSION`, basit tablo/trigger ve rollback testiyle sınanır. Microsoft SQL Server container'larında ARM/Rosetta emülasyonunu desteklemiyor; bu kurulumun çalışacağı garanti edilemez. Çalışıyorsa okul prototipi için yerel risk kaydıyla devam edilir. Çalışmıyorsa 7 Kasım'da çözülmesi gereken engeldir: Alp'e ait/ayrılmış x86-64 SQL Server çalışma ortamı gerekir; Efe'nin sürekli açık bilgisayarı varsayılmaz. SQLite/H2 ile devam edip MSSQL doğrulaması yapılmış gibi rapor yazılmaz. Veritabanı diskleri/volume'ları Git'e alınmaz.

### 3.2 Ortam değişkenleri

Backend `application.yml` aşağıdaki işletim sistemi ortam değişkenlerini okur. Spring Boot'un `.env` dosyasını kendiliğinden yüklediği varsayılmaz; `.env.example` yalnızca açıklayıcı şablondur. IntelliJ Run Configuration veya VS Code launch/environment üzerinden yerelde girin.

| Değişken | Örnek / kural |
| :---- | :---- |
| DB\_URL | `jdbc:sqlserver://localhost:1433;databaseName=AnadoluHotels;encrypt=true;trustServerCertificate=true` — son seçenek yalnızca bu yerel prototip için |
| DB\_USER / DB\_PASSWORD | Ayrı yerel uygulama hesabı; `sa` ile uygulama çalıştırılmaz |
| JWT\_SECRET\_BASE64 | Base64 kodlanmış en az 32 rastgele bayt; repoda gerçek değer yok |
| MAIL\_ENABLED | `false`; gerçek test sırasında `true` |
| MAIL\_USERNAME / MAIL\_PASSWORD | Gmail adresi / uygunsa uygulama şifresi |
| UPLOAD\_DIR | `./runtime/uploads` |
| FRONTEND\_ORIGIN | `http://localhost:5173` |
| VITE\_API\_BASE\_URL | Frontend `.env.local` içinde `http://localhost:8080/api/v1` |

Gmail için hesap uygunluğu ve iki adımlı doğrulama kontrol edilir; uygulama şifresi seçeneği her hesapta bulunmayabilir. Normal hesap şifresini koda yazmayın. E-posta dışında tüm prototip yerelde çalışır. İki kişinin yerel veritabanları aynı seed'den kurulabilir; sonradan yapılan günlük rezervasyonlar otomatik senkronize olmaz.

## 4\. Değişmeyecek iş kuralları

### 4.1 Tarih, kapasite, müsaitlik

- Konaklama tarihleri `date`, aralık **\[check\_in\_date, check\_out\_date)**. 10–12 Kasım iki gecedir: 10 ve 11 Kasım. Öncekinin çıkış günü sonraki rezervasyonun giriş günü olabilir.  
- Dört otel de `Europe/Istanbul` saat dilimindedir. Giriş 14.00, çıkış 12.00. Veritabanındaki olay zamanları UTC `datetime2(3)`; API'de `Z` ile ISO-8601. `date` alanlarına saat/UTC dönüşümü uygulanmaz.  
- En az 1, en fazla 30 gece; başlangıç otelin yerel bugününden önce olamaz ve en fazla 365 gün ileride olabilir. Başlangıç bugün ise planlanan çıkış zamanı hâlâ gelecekte olmalıdır. Tarihler tüm akış boyunca sabittir.  
- Standart kapasite 2, deluxe 3, suit 4\. Oda başı fiyat, kişi sayısından bağımsızdır. `party_size` 1..kapasite. Kapasite azaltma, gelecekteki geçerli rezervasyonları bozacaksa reddedilir.  
- Misafir oda tipini seçer; sistem o tipte uygun en küçük oda numarasını deterministik olarak atar. Doluysa diğer uygun oda denenir; son oda yarışını veritabanı kazanır.  
- Müsaitliği `CONFIRMED`, `CHECKED_IN` ve süresi dolmamış `PENDING` engeller. `CANCELLED`, `EXPIRED`, `NO_SHOW`, `COMPLETED` engellemez. Bununla birlikte tarih geçmişi yeni rezervasyonla geriye dönük değiştirilmez.  
- `rooms.status` odanın şu anki operasyon durumudur; gelecekteki takvimin yerine geçmez. `MAINTENANCE` satışa kapalıdır. `CLEANING` veya halen `OCCUPIED` olan oda, çakışmayan gelecek tarih için satılabilir; check-in anında `AVAILABLE` olmak zorundadır. Arama yanıtında oda numarası/operasyon durumu misafire açılmaz.  
- Bakım geçişi, o odada devam eden veya gelecekteki aktif rezervasyon varsa reddedilir. Tarihli bakım takvimi bu sürümde yoktur. Oda tipi/oda pasifleştirme de mevcut rezervasyonların yerine getirilmesini engelleyemez.

### 4.2 Rezervasyon ve 30 dakika

Üye misafir veya resepsiyon rezervasyon başlatır. Sitede arama herkese açık, rezervasyon için giriş zorunludur. Resepsiyon hesabı olmayan misafir adına rezervasyon açabilir; rezervasyon sahibi `guests` kaydıdır, kullanıcı hesabı olmak zorunda değildir.

`PENDING` kaydı ve oda ataması başarıyla commit edilince süre başlar. `hold_expires_at = created_at + 30 dakika`. Kişisel bilgiler sonradan aynı rezervasyona eklenir. Ödeme için konaklayacak kişi sayısı `party_size` ile tam eşit olmalıdır; rezervasyon sahibi odada kalmıyorsa ayrıca konaklayan olarak sayılmaz.

Demo ödeme başarıyla kaydedilince oda bedelinin tamamı tahsil edilmiş kabul edilir ve rezervasyon otomatik `CONFIRMED` olur. Personel onayı yoktur. Başarısız ödeme onay oluşturmaz. Sunucu saati yetkilidir; tam son anda `now >= hold_expires_at` ise ödeme kabul edilmez. Misafir yeniden arar. Sayfa yenilemek süreyi uzatmaz.

Süre bitimi hem dakikada bir çalışan görevle hem yeni rezervasyon/ödeme procedure'ünün başında kontrol edilir. Uygulama kapalıyken temizlik görevi çalışmasa da müsaitlik sorgusu zamanı geçmiş `PENDING` kaydını bloke saymaz; yeni oda tahsisinden önce onun envanter kilitleri transaction içinde temizlenir.

### 4.3 Fiyat ve hizmet

TRY; tüm paralar `decimal(12,2)` / Java `BigDecimal`. Her gece için o otelin oda tipindeki geçerli sezon fiyatı, yoksa temel fiyat kullanılır. Sezon aralıkları da `[start_date,end_date)` ve aynı oda tipinde çakışamaz. 1–3 Aralık 1 ve 2 Aralık gecelerini kapsar.

`reservation_nights` her gecenin anlaşılmış tutarını saklar. Kullanıcı 30 dakika içinde öderse bu teklif korunur; yönetici arada fiyat değiştirince fiyat tekrar hesaplanmaz. Süre bitip yeni rezervasyon oluşturulursa yeni fiyat uygulanır. Onaylı rezervasyonun tarihi/odası değiştirilemez; iptal ve yeni rezervasyon gerekir.

Hizmetler `adet × işlem anındaki birim fiyat`. Hizmet fiyatı sonradan değişirse geçmiş tüketim etkilenmez. Hizmetler: kahvaltı, spa, otopark, oda servisi; hepsi adet bazlı. Katalogdaki fiyat/aktiflik yöneticiye aittir. Resepsiyon hatalı hizmeti gerekçeyle `VOID` yapabilir; kayıt silinmez.

### 4.4 İptal, gelmeme, erken/geç çıkış

- Ücretli rezervasyonun sahibi veya otelin resepsiyonu, check-in öncesinde iptal edebilir. Planlanan girişe **en az 24 saat** varsa oda bedelinin %50'si, daha az varsa %0'ı demo iade edilir. Eşik planlanan 14.00 giriş zamanına göre UTC olarak hesaplanır. İade iki ondalığa yuvarlanır.  
- Ödenmemiş `PENDING` iptalinde iade yoktur. İptal işleminde durum, iade, oda kilitlerinin serbest bırakılması ve log tek transaction'dır. İkinci iptal isteği ikinci iade üretmez.  
- İade gerçek para göndermez. Bölünmüş ödemede iade asıl tahsilatlara orantılı dağıtılır; son satıra kuruş farkı eklenerek toplam tam eşitlenir. İade satırı ilgili asıl ödeme satırını gösterir.  
- Check-in sonrası erken ayrılma `COMPLETED` olur; kullanılmayan gece için iade yoktur. Gelecekteki oda kilitleri checkout ile serbest kalır. Oda temizlikten sonra tekrar kullanılabilir.  
- Beklenen giriş gününün ertesi günü 14.00'ten sonra hâlâ gelmemiş `CONFIRMED` rezervasyonu resepsiyon `NO_SHOW` yapabilir. İade yoktur; oda kilitleri kaldırılır. Otomatik ek ceza yoktur.  
- Resepsiyon açıkça `lateCheckout=true` seçerse geç çıkış ücreti, anlaşılmış **son gece fiyatı × 2**, bir defa eklenir. Normal checkout butonuna birkaç saniye geç basılması tek başına ceza oluşturmaz; saat geçmişse personel açık karar vermelidir ve bu karar loglanır.  
- Geç çıkış en fazla planlanan çıkış gününün sonuna kadardır. Aynı gün başka aktif rezervasyonun planlanan giriş saatini ihlal ediyorsa izin verilmez. Bir gece daha kalmak yeni müsaitlik kontrolüyle yeni rezervasyondur.

### 4.5 Ödeme ve check-out

Ödeme ekranında her yerde “Demo ödeme — gerçek tahsilat yapılmaz” ifadesi bulunur. Kart numarası, CVV, cüzdan anahtarı veya gerçek banka dekontu alınmaz. Kullanıcı yöntem seçer ve demo işlemi tamamlar. `CARD`, `CASH`, `BANK_TRANSFER`, `DIGITAL_WALLET`, `CRYPTO_DEMO`, `OTHER` başlangıç yöntemleridir. Bütün tutarlar TRY'dir; gerçek kripto kuru/transferi yoktur. Nakit+kart, iki ödeme satırından oluşur; ayrı bir yöntem değildir.

Rezervasyonda oda bedeli tam ödenir. Hizmet ve geç çıkış tutarı check-out'ta ödenir. Net tahsilat \= CHARGE toplamı − REFUND toplamı. Check-out'un kalan bakiyesi sunucuda hesaplanır; sıfırın altında olamaz. İstemcinin gönderdiği toplam güvenilir kabul edilmez. Ödeme parçaları toplamı kalan bakiyeye tam eşit değilse işlem reddedilir. Bakiye sıfırsa boş ödeme listesi kabul edilir; sıfır tutarlı yapay ödeme satırı eklenmez.

Check-out tek SQL transaction'ı: yetki/durum kontrolü → varsa geç çıkış satırı → toplam hesaplama → ödeme parçaları → gerçek çıkış zamanı → rezervasyon `COMPLETED` → trigger ile oda `CLEANING` ve açık temizlik işi → commit. Herhangi bir hata bütün adımları geri alır. Rezervasyonda önceden alın2mış oda ödemesi tekrar alınmaz.

### 4.6 Rol sınırları

| İşlem | GUEST | RECEPTION | ADMIN |
| :---- | :---- | :---- | :---- |
| Otel/oda tipi/olanak/yorum görüntüleme | Herkese açık | Herkese açık | Herkese açık |
| Rezervasyon/iptal/geçmiş | Kendi kayıtları | Kendi otelinin kayıtları | Tümü |
| Check-in/out, hizmet, tahsilat | Yok | Kendi oteli | Tümü |
| Temizlik personeli yönetimi/görev atama | Yok | Kendi otelinin HOUSEKEEPING personeli | Tümü |
| Resepsiyon/yönetici hesabı oluşturma | Yok | Yok | Var |
| Oda/oda tipi/sezon/hizmet fiyatı | Okuma | Okuma | CRUD |
| Otel içeriği/görsel yönetimi | Yok | Yok | Var |
| Operasyon ekranları | Yok | Kendi oteli | Tümü |
| Gelir/doluluk raporları | Yok | Yok | Tümü |
| Yorum yazma | Kendi tamamlanmış rezervasyonu | Yok | Yorum gizleme |

Yönetici tüm otelleri görür. Resepsiyonun oteli `staff.hotel_id` ile bulunur; request'teki hotelId'ye güvenilmez. Kat görevlisinin personel kaydı vardır ama bu sürümde ayrı login/rolü yoktur. Resepsiyon başka otelin personelini/rezervasyonunu kimliğini tahmin ederek okuyamaz. Kullanılmış kayıtlar DELETE isteğinde fiziksel silinmez, pasifleştirilir. Geçmiş finansal kayıtlar silinmez.

## 5\. Durum sözleşmesi

```
stateDiagram-v2
    [*] --> PENDING
    PENDING --> CONFIRMED: Tam demo ödeme
    PENDING --> EXPIRED: 30 dakika doldu
    PENDING --> CANCELLED: Vazgeçildi
    CONFIRMED --> CANCELLED: İptal politikası
    CONFIRMED --> CHECKED_IN: Resepsiyon giriş
    CONFIRMED --> NO_SHOW: Gelmeme kaydı
    CHECKED_IN --> COMPLETED: Bakiye sıfır ve çıkış
```

Terminal durumdan tekrar aktif duruma geçilmez. `CONFIRMED` rezervasyonda yeterli ödeme, `CHECKED_IN` için tek açık stay, `COMPLETED` için gerçek çıkış ve sıfır bakiye bulunmalıdır. Bu değişiklikler yalnızca ilgili procedure üzerinden yapılır. Oda: `AVAILABLE → OCCUPIED → CLEANING → AVAILABLE`; bakım `AVAILABLE ↔ MAINTENANCE`. Temizlik bitmeden yeni check-in yoktur.

## 6\. Veritabanı adlandırma ve ortak kurallar

SQL: `dbo`, çoğul `snake_case`; Java sınıfları `PascalCase`; JSON `camelCase`. Bütün ilişkiler açık FK'dir; varsayılan silme `NO ACTION`. Kimlikler SQL `int identity(1,1)`, Java `Integer`, JSON number; bu prototipte bigint/JavaScript hassasiyet problemi yaratılmaz. UUID yalnızca işlem anahtarlarında kullanılır.

Sütun tablolarında **NN** \= `NOT NULL`, **N** \= NULL kabul eder. `id` sözü ilgili tablonun PK kimliğidir. Para negatif olamaz; ödeme ve tüketim satırları ayrıca \>0'dır. `created_at` aksi belirtilmedikçe NN, `SYSUTCDATETIME()` varsayılanıdır. `is_active` NN `bit DEFAULT 1`. `row_version` NN `rowversion`, SQL üretir; uygulama yazmaz. Katalog güncellemelerinde API bunu Base64 `version` olarak taşır ve eski sürümde 409 döner.

Email kullanıcı girişinde trim ve küçük harfe çevrilir; unique değer bu normalize biçimde saklanır. Telefon `nvarchar(25)`; kimlik belgesi sayısal tip değildir (başında sıfır olabilir). Tüm örnek kimlik ve iletişim bilgileri sentetiktir. Kamuya açık API'lerde kimlik numarası/doğum tarihi yoktur. Audit ve e-posta içeriği parola/JWT/kart verisi içermez.

## 7\. Tam veri sözlüğü

### 7.1 hotels — Otel

| Sütun | SQL tipi | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK, NN |
| code | varchar(10) | NN, UNIQUE: IST/ANK/SIV/CNK |
| name | nvarchar(120) | NN |
| city | nvarchar(60) | NN |
| address | nvarchar(300) | NN, demo adresi |
| phone | nvarchar(25) | NN |
| contact\_email | nvarchar(254) | NN |
| description | nvarchar(2000) | NN |
| timezone | varchar(50) | NN DEFAULT 'Europe/Istanbul' |
| check\_in\_time | time(0) | NN DEFAULT '14:00' |
| check\_out\_time | time(0) | NN DEFAULT '12:00' |
| is\_active / created\_at / row\_version | ortak tipler | NN |

### 7.2 amenities, hotel\_amenities — Olanaklar

| Tablo | Sütunlar ve kurallar |
| :---- | :---- |
| amenities | `id int identity PK`, `code varchar(30) NN UNIQUE`, `name nvarchar(80) NN`, `icon_key varchar(40) NN`, `is_active bit NN DEFAULT 1` |
| hotel\_amenities | `hotel_id int NN FK hotels`, `amenity_id int NN FK amenities`; birleşik PK `(hotel_id,amenity_id)` |

Başlangıç: Wi-Fi, kahvaltı alanı, otopark, toplantı salonu, spor salonu; her otelde hepsi bulunmak zorunda değildir. `icon_key` frontend'deki sabit ikon eşlemesine gider; veritabanına HTML/SVG kodu yazılmaz.

### 7.3 hotel\_images — Görseller

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| hotel\_id | int | NN FK hotels |
| storage\_key | nvarchar(255) | NN, sunucunun ürettiği benzersiz dosya adı; UNIQUE |
| alt\_text | nvarchar(160) | NN |
| sort\_order | int | NN DEFAULT 0, \>=0 |
| is\_cover | bit | NN DEFAULT 0; hotel\_id üzerinde `WHERE is_cover=1` filtered unique index |
| created\_at | datetime2(3) | NN |

Dosya JPG/PNG/WebP, en fazla 5 MB; uzantı ve içerik türü doğrulanır. Sunucu rastgele ad verir, gelen dosya adı path olarak kullanılmaz. Kapak değişiminde önce eski kapak kaldırılıp yeni kapak aynı transaction'da işaretlenir. Dosya değişimi eski dosyayı commit olmadan silmez; dosya bulunamıyorsa arayüz yerel placeholder gösterir. Runtime görseller Git'e girmez; seed görseller `frontend/public/images` altında bulunabilir.

### 7.4 room\_types — OdaTipi

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| hotel\_id | int | NN FK hotels |
| code | varchar(20) | NN; STANDARD/DELUXE/SUITE; UNIQUE(hotel\_id,code) |
| name | nvarchar(80) | NN |
| capacity | tinyint | NN CHECK 1..10; seed 2/3/4 |
| description | nvarchar(1000) | NN |
| base\_price | decimal(12,2) | NN CHECK \>0 |
| is\_active / created\_at / row\_version | ortak | NN |

### 7.5 rooms — Oda

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| room\_type\_id | int | NN FK room\_types |
| room\_number | varchar(10) | NN; UNIQUE(room\_type\_id,room\_number) tek başına yeterli DEĞİL |
| floor\_number | smallint | NN CHECK \-5..100 |
| opened\_on | date | NN; odanın fiziksel envantere katıldığı gün, oluşturulduktan sonra değişmez |
| status | varchar(20) | NN DEFAULT AVAILABLE; AVAILABLE/OCCUPIED/CLEANING/MAINTENANCE |
| is\_active / created\_at / row\_version | ortak | NN |

`hotel_id` room\_type üzerinden türetilir, tekrar saklanmaz. **Oda numarası otel içinde benzersiz olmalıdır:** `tr_rooms_validate` room\_types join'i ile aynı otelde aynı numarayı engeller; oda oluşturma procedure'ü otel kilidi alır. Farklı otellerde 101 olabilir. Bu tasarımın 3NF gerekçesi rapora yazılır. Oda tipi başka otele taşınamaz, kullanılan odanın tipi/numarası değiştirilemez; açıklama/aktiflik güvenli kurallarla değişebilir.

### 7.6 season\_prices — SezonFiyati

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| room\_type\_id | int | NN FK room\_types |
| name | nvarchar(80) | NN |
| start\_date / end\_date | date | NN; start\_date \< end\_date |
| nightly\_price | decimal(12,2) | NN CHECK \>0 |
| is\_active / created\_at / row\_version | ortak | NN |

Aynı oda tipinin aktif sezon aralıkları çakışamaz. Temel/sezon değişikliği yalnızca yeni teklifleri etkiler. Değişiklik, aynı oda tipi satırının kilidi altında procedure ile yapılır; trigger doğrudan SQL değişikliklerinde de çakışmayı reddeder.

### 7.7 guests — Misafir

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| first\_name / last\_name | nvarchar(80) | NN |
| document\_type | varchar(15) | NN CHECK NATIONAL\_ID/PASSPORT |
| document\_country | char(2) | NN; TR vb. |
| document\_number | nvarchar(30) | NN; UNIQUE(document\_type,document\_country,document\_number) |
| birth\_date | date | NN, geçmiş tarih; güncel güne bağlı kural procedure/validation ile |
| phone | nvarchar(25) | N; rezervasyon sahibinde zorunlu |
| email | nvarchar(254) | N; web rezervasyon sahibinde zorunlu |
| created\_at / row\_version | ortak | NN |

Misafir herhangi bir otelin malı değildir; rezervasyon ilişkisiyle otele bağlanır. Aynı kişi farklı otellerde kalabilir. E-posta indeksi vardır, misafir e-postası unique olmak zorunda değildir; kullanıcı giriş e-postası unique'dir. Tüm konaklayanların kimlik bilgileri kaydedilir. Başka birinin kimlik kaydını bilmek o kaydı güncelleme yetkisi vermez; misafir tarafı var olan kaydı sessizce değiştiremez, uyuşmazlık resepsiyona iletilir.

### 7.8 staff — Personel

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| hotel\_id | int | N FK hotels; yalnızca global MANAGER için NULL |
| first\_name / last\_name | nvarchar(80) | NN |
| job\_title | varchar(20) | NN CHECK RECEPTION/HOUSEKEEPING/MANAGER |
| phone | nvarchar(25) | N |
| hire\_date | date | NN |
| is\_active / created\_at / row\_version | ortak | NN |

HOUSEKEEPING/RECEPTION için hotel\_id zorunlu CHECK; çalışan otel transferi bu sürümde yoktur. Açık temizlik görevli personel pasifleştirilmeden görevleri devredilir. Resepsiyon yalnızca HOUSEKEEPING yaratabilir/güncelleyebilir/pasifleştirebilir.

### 7.9 users — Kullanici

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| email | nvarchar(254) | NN normalize, UNIQUE |
| password\_hash | varchar(255) | NN; BCrypt |
| role | varchar(20) | NN CHECK GUEST/RECEPTION/ADMIN |
| guest\_id | int | N FK guests, filtered UNIQUE WHERE NOT NULL |
| staff\_id | int | N FK staff, filtered UNIQUE WHERE NOT NULL |
| is\_active / created\_at / row\_version | ortak | NN |

CHECK: GUEST ise yalnızca guest\_id dolu; RECEPTION/ADMIN ise yalnızca staff\_id dolu. RECEPTION'un personeli RECEPTION ve otelli; ADMIN'in personeli MANAGER olmalı (service/procedure doğrular). Kayıt endpoint'i role/staff\_id kabul etmez; her zaman GUEST oluşturur.

### 7.10 reservations — Rezervasyon

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| reservation\_code | varchar(20) | NN UNIQUE; sunucuda üretilen tahmin edilmesi zor kod |
| booker\_guest\_id | int | NN FK guests |
| room\_id | int | NN FK rooms |
| check\_in\_date / check\_out\_date | date | NN CHECK check\_in\_date \< check\_out\_date |
| party\_size | tinyint | NN CHECK \>0; oda kapasitesi procedure'de |
| status | varchar(20) | NN; bölüm 5 enum'u |
| hold\_expires\_at | datetime2(3) | NN; ilk 30 dakika sonu, onaydan sonra tarihsel olarak korunur |
| confirmed\_at / cancelled\_at | datetime2(3) | N |
| cancellation\_reason | nvarchar(300) | N |
| created\_by\_user\_id | int | NN FK users |
| created\_at / row\_version | ortak | NN |

Hotel ve roomType oda üzerinden türetilir; oda bedeli gecelerden hesaplanır, ikinci bir değişebilir `total_price` saklanmaz. Temel kimlik/sahip/oda/tarih alanları ilk oluşumdan sonra immutable. Entity üzerinden `.save()` ile durum değiştirmek yasaktır.

### 7.11 reservation\_guests, reservation\_nights — Kişiler ve anlaşılmış fiyat

| Tablo | Sütunlar |
| :---- | :---- |
| reservation\_guests | `reservation_id int NN FK reservations`, `guest_id int NN FK guests`, `position tinyint NN CHECK >0`; PK(reservation\_id,guest\_id), UNIQUE(reservation\_id,position) |
| reservation\_nights | `reservation_id int NN FK reservations`, `night_date date NN`, `unit_price decimal(12,2) NN CHECK >0`, `season_price_id int N FK season_prices`; PK(reservation\_id,night\_date) |

Gece satırları rezervasyon tarih aralığına tam eşit sayıda ve ardışık olmalı; procedure tek transaction'da üretir. Fiyat satırları PENDING oluştuğu anda yazılır, sonra güncellenmez. season\_price\_id yalnızca kaynağı izler; fiyat tekrar bu tablodan okunmaz. Konaklayanların listesi PENDING iken sahibi/resepsiyonca düzenlenir, ödeme sonrası dondurulur; check-in'de resepsiyon yalnızca doğrulama yapar.

### 7.12 room\_night\_locks, calendar\_dates — Veritabanı çakışma garantisi

| Tablo | Sütunlar |
| :---- | :---- |
| room\_night\_locks | `room_id int NN FK rooms`, `night_date date NN`, `reservation_id int NN FK reservations`; **PK(room\_id,night\_date)**; UNIQUE(reservation\_id,night\_date) |
| calendar\_dates | `calendar_date date NN PK`; 2025-01-01..2031-12-31 arası takvim |

Kilitteki oda/gece bir transaction içinde tek rezervasyona ait olabilir. Trigger aktif rezervasyonun gecelerini bu tabloya ekler; aynı geceye ikinci insert unique PK ihlaliyle rollback olur. Yalnızca Java'da önce kontrol etmek yeterli değildir. Bu tablo anlaşılmış fiyatı saklamaz; rezervasyonun serbest bırakılabilen envanter tahsisidir. Rezervasyonun oda kimliğiyle kilit oda kimliğinin eşitliği trigger tarafından korunur. Takvim dışında/eksik gece üretilecek bir talep sessizce eksik rezervasyon oluşturmaz; reddedilir.

### 7.13 stays — Konaklama

| Sütun | Tip | Null / kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| reservation\_id | int | NN FK reservations, UNIQUE |
| actual\_check\_in\_at | datetime2(3) | NN |
| actual\_check\_out\_at | datetime2(3) | N; \>= actual\_check\_in\_at |
| check\_in\_staff\_id | int | NN FK staff |
| check\_out\_staff\_id | int | N FK staff |
| created\_at / row\_version | ortak | NN |

Check-out zamanı ve personeli birlikte NULL/dolu olmalıdır. Aynı oda için ikinci açık konaklama procedure/trigger kontrolüyle engellenir. Durum ayrıca saklanmaz: çıkış zamanı NULL ise açık konaklama.

### 7.14 extra\_services, stay\_services — Hizmet

| Tablo | Sütunlar |
| :---- | :---- |
| extra\_services | `id int identity PK`, `hotel_id int NN FK hotels`, `code varchar(30) NN`, `name nvarchar(80) NN`, `unit_price decimal(12,2) NN CHECK >0`, `is_active`, `created_at`, `row_version`; UNIQUE(hotel\_id,code) |
| stay\_services | `id int identity PK`, `stay_id int NN FK stays`, `extra_service_id int NN FK extra_services`, `quantity int NN CHECK >0`, `unit_price decimal(12,2) NN CHECK >0`, `served_at datetime2(3) NN`, `added_by_staff_id int NN FK staff`, `status varchar(10) NN DEFAULT ACTIVE CHECK ACTIVE/VOID`, `void_reason nvarchar(300) N`, `voided_by_staff_id int N FK staff`, `voided_at datetime2(3) N`, `row_version` |

Tüketim fiyatını sunucu katalogdan kopyalar. Başka otelin hizmeti kullanılamaz, kapalı konaklamaya hizmet eklenemez. VOID alanları birlikte dolmalı; en çok kullanılan hizmet raporunda yalnızca ACTIVE satırlar sayılır.

### 7.15 stay\_adjustments — Geç çıkış bedeli

| Sütun | Tip | Kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| stay\_id | int | NN FK stays |
| code | varchar(20) | NN CHECK LATE\_CHECKOUT; UNIQUE(stay\_id,code) |
| amount | decimal(12,2) | NN CHECK \>0 |
| description | nvarchar(200) | NN |
| created\_by\_staff\_id | int | NN FK staff |
| created\_at | datetime2(3) | NN |

Fiyat formülü yalnızca backend/SQL'de uygulanır. Aynı talep tekrarlandığında ikinci geç çıkış satırı oluşamaz.

### 7.16 payment\_methods, payment\_operations, payments — Odeme

| Tablo | Sütunlar |
| :---- | :---- |
| payment\_methods | `id int identity PK`, `code varchar(30) NN UNIQUE`, `name nvarchar(80) NN`, `is_active bit NN DEFAULT 1` |
| payment\_operations | `id int identity PK`, `reservation_id int NN FK reservations`, `operation_type varchar(20) NN CHECK ROOM_PAYMENT/CHECKOUT/CANCELLATION`, `idempotency_key uniqueidentifier NN UNIQUE`, `request_hash char(64) NN`, `created_at datetime2(3) NN`; UNIQUE(reservation\_id,operation\_type) |
| payments | `id int identity PK`, `operation_id int NN FK payment_operations`, `stay_id int N FK stays`, `payment_method_id int NN FK payment_methods`, `entry_type varchar(10) NN CHECK CHARGE/REFUND`, `amount decimal(12,2) NN CHECK >0`, `original_payment_id int N FK payments`, `received_by_staff_id int N FK staff`, `created_at datetime2(3) NN`, `is_demo bit NN DEFAULT 1 CHECK is_demo=1` |

`operation_id` üzerinden rezervasyon bulunur; payments'te ayrıca reservation\_id kopyalanmaz. Oda ödeme anında henüz stay yoktur; **stay\_id başlangıçta NULL olabilir**. Check-in procedure'ü bu rezervasyonun geçmiş ödeme satırlarını oluşturduğu stay'e bağlar. Check-out ödemeleri stay\_id dolu oluşur. İptal edilen, hiç konaklamamış rezervasyonun stay\_id'si NULL kalır. Trigger yanlış rezervasyonun stay'ine bağlanmayı engeller. Böylece yönergedeki konaklama–ödeme ilişkisi korunurken ön ödeme de mümkün olur.

REFUND için original\_payment\_id dolu ve CHARGE satırına ait olmalı; toplam iadeler asıl tutarı aşamaz; yöntem asıl ödeme ile aynı olmalı. Başarılı işlemler bu tablolara yazılır; başarısız demo denemesi tahsilat sayılmaz. `payment_operations` yalnızca işlem başarıyla tamamlanacak transaction'da oluşur; başarısızlıkta satır da rollback olur.

İdempotency: aynı key+aynı request\_hash tekrarında ilk başarılı sonucun özeti döner. Aynı key farklı içerikte 409\. Farklı key ile aynı rezervasyonun ikinci ROOM\_PAYMENT/CHECKOUT/CANCELLATION işlemi unique kural/durum nedeniyle reddedilir. Hash normalize iş alanlarından üretilir; JSON property sırası sonucu değiştirmez. İkinci başarısız ödeme denemesi yeni anahtarla yapılabilir.

### 7.17 cleaning\_tasks — TemizlikKaydi

| Sütun | Tip | Kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| room\_id | int | NN FK rooms |
| assigned\_staff\_id | int | N FK staff; HOUSEKEEPING ve aynı otel |
| created\_by\_staff\_id | int | NN FK staff; checkout personeli |
| status | varchar(15) | NN DEFAULT PENDING; PENDING/IN\_PROGRESS/DONE |
| notes | nvarchar(300) | N |
| created\_at | datetime2(3) | NN |
| started\_at / completed\_at | datetime2(3) | N |
| row\_version | rowversion | NN |

`WHERE completed_at IS NULL` room\_id üzerinde filtered unique index: odada tek açık temizlik işi. Checkout trigger'ı atanmamış PENDING iş oluşturur. Resepsiyon atar, başlatır ve bitirir. IN\_PROGRESS/DONE için aktif HOUSEKEEPING görevlisi atanmış olmalı. DONE kaydı için completed\_at dolu; oda AVAILABLE olur. Tarihler sıralı olmalı. Son temizlik tarihi yalnızca DONE işlerden MAX(completed\_at)'dır.

### 7.18 reviews — Yorum ve puan

| Sütun | Tip | Kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| reservation\_id | int | NN FK reservations UNIQUE |
| rating | tinyint | NN CHECK 1..5 |
| comment | nvarchar(1000) | NN; uygulamada trim sonrası 10..1000 karakter |
| is\_visible | bit | NN DEFAULT 1 |
| created\_at / row\_version | ortak | NN |

Yazan kişi rezervasyonun sahibi olmalı, rezervasyon COMPLETED olmalı. Otel ve misafir ayrıca kopyalanmaz. Yönetici görünürlüğü değiştirebilir; halka açık yanıtta yalnızca ad ve soyad baş harfi gösterilir, e-posta/oda/kimlik yoktur. Metin HTML olarak çalıştırılmaz.

### 7.19 audit\_logs — IslemLog

| Sütun | Tip | Kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| table\_name | varchar(50) | NN |
| record\_id | int | NN |
| action | varchar(10) | NN INSERT/UPDATE/DELETE |
| old\_values / new\_values | nvarchar(max) | N; yalnızca seçili teknik alanlar, JSON |
| actor\_user\_id | int | N FK users; seed/job işlemlerinde NULL |
| source | varchar(20) | NN DEFAULT DATABASE; API/JOB/SEED/DATABASE |
| occurred\_at | datetime2(3) | NN DEFAULT SYSUTCDATETIME() |

Rezervasyon logu status/oda/tarihleri; ödeme logu tutar/yöntem/işlem türünü yazar. Kimlik belgesi, parola ve iletişim bilgilerini kopyalamaz. FK'siz çok tablolı record\_id teknik audit referansıdır. Trigger set-based çalışır; tek insert içinde birden fazla satırı da loglar. Başarısız transaction'ın audit satırları da geri alınır; başarılı değişiklik geçmişiyle başarısız girişim logu aynı kavram değildir.

### 7.20 email\_outbox — Bildirim kuyruğu

| Sütun | Tip | Kural |
| :---- | :---- | :---- |
| id | int identity | PK |
| reservation\_id | int | NN FK reservations |
| event\_type | varchar(30) | NN CHECK RESERVATION\_CONFIRMED; UNIQUE(reservation\_id,event\_type) |
| recipient\_email | nvarchar(254) | NN; onay anındaki adres |
| status | varchar(15) | NN DEFAULT PENDING; PENDING/PROCESSING/SENT/FAILED |
| attempts | tinyint | NN DEFAULT 0 |
| next\_attempt\_at | datetime2(3) | NN DEFAULT SYSUTCDATETIME() |
| claimed\_at / sent\_at | datetime2(3) | N |
| last\_error | nvarchar(500) | N; temizlenmiş hata, şifre yok |
| created\_at | datetime2(3) | NN |

Oda ödeme/onay procedure'ü aynı transaction'da outbox kaydı ekler. Ayrı job commit olmuş kayıtları alıp e-posta gönderir; SMTP hatası rezervasyonu geri almaz. 3 deneme, artan bekleme; 5 dakikadan eski PROCESSING kaydı yeniden denenebilir. SMTP'de gönderim sonrası çökme halinde nadiren tekrar e-posta olabilir; outbox çift tahsilatı engelleyen mekanizma değildir. Seed/test verisi gerçek posta kuyruğuna düşmez.

### 7.21 schema\_migrations — Yerel kurulum geçmişi

`version varchar(30) PK`, `checksum char(64) NN`, `applied_at datetime2(3) NN DEFAULT SYSUTCDATETIME()`. Migration runner tarafından kullanılır; uygulama entity'si/ekranı yoktur. Uygulanmış dosyanın checksum'ı değişirse runner durur. Düzeltme yeni migration'dır.

### 7.22 Normalizasyon ve ER bağlantıları

Otel → oda tipi → oda; misafir → rezervasyon → konaklama; rezervasyon ↔ misafir (reservation\_guests); rezervasyon → gece fiyatları; konaklama → hizmet/ek ücret; rezervasyon → ödeme işlemi → ödeme; oda → temizlik. Olanaklar çoktan çoğa ara tablodadır. Oda/hizmet/sezon adları işlem tablolarında tekrar edilmez. Night unit\_price ve hizmet unit\_price, işlem anındaki anlaşmanın bağımsız tarihsel niteliğidir; güncel katalog fiyatının kopya önbelleği değildir. 3NF açıklamasında bu farkı gerekçelendirin. Toplamlar view/procedure ile türetilir.

```
erDiagram
    HOTELS ||--o{ ROOM_TYPES : owns
    ROOM_TYPES ||--o{ ROOMS : contains
    ROOM_TYPES ||--o{ SEASON_PRICES : prices
    ROOMS ||--o{ RESERVATIONS : booked
    GUESTS ||--o{ RESERVATIONS : books
    RESERVATIONS ||--o{ RESERVATION_GUESTS : includes
    GUESTS ||--o{ RESERVATION_GUESTS : stays
    RESERVATIONS ||--|{ RESERVATION_NIGHTS : quotes
    RESERVATIONS ||--o| STAYS : becomes
    RESERVATIONS ||--o{ PAYMENT_OPERATIONS : settles
    PAYMENT_OPERATIONS ||--o{ PAYMENTS : splits
    STAYS |o--o{ PAYMENTS : links
    STAYS ||--o{ STAY_SERVICES : consumes
    EXTRA_SERVICES ||--o{ STAY_SERVICES : defines
    STAYS ||--o{ STAY_ADJUSTMENTS : adds
    ROOMS ||--o{ CLEANING_TASKS : cleaned
```

Bu kompakt şema ana işlem ilişkileridir. Teslimde `docs/er-diagram.mmd`, yukarıdaki **27 tablonun tamamını**, PK/FK alanlarını, nullable ilişkileri ve yardımcı tabloları da kapsayacak şekilde genişletilir; yalnızca bu özet teslim edilmez.

## 8\. SQL nesneleri ve transaction sınırları

### 8.1 Trigger listesi — minimumun üzerinde, görevleri ayrı

| Ad | Tablo / olay | İçerik ve hata davranışı |
| :---- | :---- | :---- |
| tr\_reservations\_inventory | reservations AFTER INSERT, UPDATE, DELETE | inserted/deleted üzerinden etkilenen rezervasyonların tahsislerini set-based günceller. Aktif rezervasyonlar için takvimden geceler üretir. Tarih aralığı çakışmasını kontrol eder; room\_night\_locks PK'si eşzamanlı isteklerde de ikinci tahsisi engeller. Terminal duruma geçenlerin kilitlerini siler. Geçersiz tarih/gece sayısı ve değiştirilemez alan değişikliği THROW ile reddedilir. |
| tr\_stays\_room\_status | stays AFTER INSERT, UPDATE | Check-in'de AVAILABLE oda → OCCUPIED; check-out'ta → CLEANING ve tek açık cleaning\_tasks kaydı. İlgili personel/otel ve tek açık stay kontrolü. Status değişiminin sahibi bu trigger'dır; Java ayrıca status yazmaz. |
| tr\_reservations\_audit | reservations AFTER INSERT, UPDATE, DELETE | Her değişen satır için audit\_logs; status/oda/tarihler ve actor. |
| tr\_payments\_audit | payments AFTER INSERT, UPDATE, DELETE | Her satır için audit\_logs; tutar/yöntem/tür ve actor. |
| tr\_payments\_validate | payments AFTER INSERT, UPDATE | stay–rezervasyon eşleşmesi; iade ilişkisinin doğruluğu; negatif/aşırı iade engeli. |
| tr\_rooms\_validate | rooms AFTER INSERT, UPDATE | Otel içinde oda numarası benzersizliği ve kullanılan odanın değişmezliği. Aynı otelin parent hotels satırına UPDLOCK,HOLDLOCK ile sıralı kilit alınarak doğrudan SQL yarışları da kontrol edilir. |
| tr\_season\_prices\_validate | season\_prices AFTER INSERT, UPDATE | Oda tipi parent satırına sıralı kilit; aynı tipte aktif sezon kesişmesini engeller. |
| tr\_cleaning\_tasks\_room\_status | cleaning\_tasks AFTER UPDATE | Yeni DONE geçişinde completed\_at doğrular, oda CLEANING ise AVAILABLE yapar; tekrar DONE ikinci yan etki üretmez. |

SQL trigger'ı bir satır için bir kere çalışır varsaymayın. `SELECT @id=id FROM inserted` ile çok satırdaki diğer kayıtları kaybetmeyin. Parent kilitleri çok satırlı işlemde artan id sırasıyla alınır; deadlock yine oluşursa transaction geri alınır, uygulama güvenli 409/yeniden dene yanıtı verir. Doğruluk, yalnızca bir ön SELECT'in sonucuna dayanmaz.

### 8.2 Procedure sözleşmeleri

SQL parametre adları `@PascalCase`; JSON alanları aşağıda camelCase'dir. Tüm lifecycle yazma procedure'leri `@ActorUserId int` alır, kullanıcı/rol/otel/sahipliği veritabanından doğrular. API de aynı kontrolü yapar. `SET XACT_ABORT ON`, `TRY/CATCH`, hata halinde `IF XACT_STATE()<>0 ROLLBACK; THROW;` kullanılır. İşlem procedure'ü transaction'ının sahibidir; Java'dan aynı işlem için açık JPA transaction'ı içinde çağrılmaz. Tek JDBC çağrısı autocommit bağlantıda procedure'ün atomik transaction'ını tamamlar.

| Ad | Girdi | Çıktı / görev |
| :---- | :---- | :---- |
| usp\_find\_available\_rooms | HotelId, RoomTypeId nullable, CheckInDate, CheckOutDate, PartySize | Her uygun fiziksel oda için room\_id, room\_type\_id, room\_number, total\_room\_amount. API misafire bunları oda tipine gruplayıp availableCount ve geceleri döndürür; oda numarasını saklar. Zamanı dolmuş PENDING'i engel saymaz. |
| usp\_create\_reservation\_hold | ActorUserId, BookerGuestId, RoomTypeId, CheckInDate, CheckOutDate, PartySize | Önce süresi dolmuş hold'ları temizler; uygun oda bulur, PENDING ve gece fiyatlarını aynı transaction'da ekler. reservation\_id, reservation\_code, hold\_expires\_at, total\_room\_amount döner. |
| usp\_set\_reservation\_guests | ActorUserId, ReservationId, GuestsJson | JSON array doğrular, sentetik/normal misafir kaydı eşlemesini ve listeyi PENDING iken atomik günceller. Liste boyutu partySize'a eşit; ücret bilgisi kabul etmez. |
| usp\_pay\_reservation | ActorUserId, ReservationId, IdempotencyKey, RequestHash, PartsJson | Rezervasyonu kilitler; süre ve kişiler, toplam doğrular; operation/payments, CONFIRMED ve outbox aynı transaction. Onay özeti döner. |
| usp\_expire\_reservations | NowUtc nullable | Üretimde varsayılan SYSUTCDATETIME; sadece geliştirme test script'inde kontrollü zaman kullanılabilir. Batch halinde PENDING→EXPIRED, kilitleri trigger kaldırır. Uygulama endpoint'i test saati kabul etmez. |
| usp\_cancel\_reservation | ActorUserId, ReservationId, Reason, IdempotencyKey, RequestHash | İade eşik kontrolü, gerekiyorsa parçalı refund, CANCELLED, tahsis bırakma. refund\_amount ve yeni durum. |
| usp\_mark\_no\_show | ActorUserId, ReservationId, Reason | Yetki ve zaman kontrolü; CONFIRMED→NO\_SHOW, iade yok. |
| usp\_check\_in | ActorUserId, ReservationId | Başlangıç zamanı gelmiş, bitiş geçmemiş, tam ödenmiş CONFIRMED ve hazır oda; stay ekler; eski ödeme satırlarını stay'e bağlar; CHECKED\_IN. |
| usp\_add\_stay\_service | ActorUserId, StayId, ExtraServiceId, Quantity | Açık stay ve aynı otel; fiyatı katalogdan okur; ACTIVE tüketim. |
| usp\_void\_stay\_service | ActorUserId, StayServiceId, Reason | Açık stay, aynı otel; ACTIVE→VOID. |
| usp\_calculate\_stay\_total | ActorUserId, StayId | room\_amount, services\_amount, adjustments\_amount, total\_amount, charged\_amount, refunded\_amount, net\_paid\_amount, balance\_amount. Oda tutarı snapshot gecelerinden gelir. |
| usp\_check\_out | ActorUserId, StayId, LateCheckout, PartsJson, IdempotencyKey, RequestHash | Bölüm 4.5'teki atomik checkout; final fatura ve actual\_check\_out\_at. |
| usp\_monthly\_hotel\_report | ActorUserId, HotelId nullable, Year, Month | Doluluk, oda-gece, net tahsilat, hesaplanan konaklama geliri. Aşağıdaki tanımlar. |
| usp\_period\_hotel\_report | ActorUserId, HotelId nullable, FromDate, ToDate | Aynı ölçümler \+ oda tipi net tahsilatı, en çok hizmet, iptal oranı; ayrı resultset'ler. |
| usp\_upsert\_room | ActorUserId, RoomId nullable, RoomTypeId, RoomNumber, FloorNumber, OpenedOn, IsActive, Version nullable | Otel kilidiyle benzersiz oda numarası ve aktif rezervasyon kontrolü. Yeni oda için opened\_on, sonradan değişmez. |
| usp\_upsert\_season\_price | ActorUserId, SeasonPriceId nullable, RoomTypeId, Name, StartDate, EndDate, NightlyPrice, IsActive, Version nullable | Parent oda tipi kilidi, çakışma ve sürüm kontrolü. |
| usp\_change\_room\_maintenance | ActorUserId, RoomId, InMaintenance, Version | AVAILABLE/MAINTENANCE arasında güvenli geçiş; aktif rezervasyon engeli. |
| usp\_update\_cleaning\_task | ActorUserId, CleaningTaskId, AssignedStaffId nullable, Status, Notes nullable, Version | Aynı otel/görevli, sıra ve sürüm kontrolü; DONE trigger'ı. |

`PartsJson`: `[{"methodCode":"CARD","amount":"3000.00"}]`. `GuestsJson` aşağıdaki occupants şemasıdır. JSON `OPENJSON ... WITH` ile açık tiplere ayrılır; boş/geçersiz alan sessizce NULL bırakılmaz. Finansal işlemlerden sonra sıradan CRUD yapılmaz.

**Kilit düzeni:** Hold oluşturma için `sp_getapplock` kaynağı `inventory:roomtype:<id>`, Exclusive/Transaction, 5 saniye; sonra oda satırı ve geceler. Ödeme/iptal/expire/check-in/check-out için önce `reservation:<id>` transaction applock; sonra rezervasyon ve oda satırı UPDLOCK. Bütün bu procedure'ler aynı sırayı izler. Trigger'ın unique oda-gece PK kontrolü son doğruluk güvencesidir. Başarısız applock dönüşü (\<0) başarı sayılmaz. SQL timeout/deadlock durumunda hatayı yutup onay dönülmez. Veritabanının bu prototipte READ\_COMMITTED\_SNAPSHOT ayarı OFF olarak standardize edilir; kontrollerde gerekli UPDLOCK/HOLDLOCK açıkça kullanılır. Başka bir procedure içinden çağrılan expire/hesap yardımcıları dış işlemi COMMIT etmez; transaction sahibi yalnızca dış workflow'dur. Expire job'u standalone çağrıda kendi transaction'ını açar.

**Yetki ve actor:** JDBC çağrısından önce actor `SESSION_CONTEXT` içine set edilir, aynı bağlantıda işlem tamamlanınca finally'de temizlenir; pooled connection'da önceki kullanıcının actor bilgisi kalmaz. Asıl yetki kontrolü procedure parametresi ve users/staff sorgusudur. `SESSION_CONTEXT` yalnızca audit kaynağıdır.

### 8.3 View'lar

| View | Alanlar |
| :---- | :---- |
| vw\_today\_arrivals\_departures | hotel\_id, reservation\_id, reservation\_code, room\_number, booker\_name, event\_type ARRIVAL/DEPARTURE, planned\_at\_utc, reservation\_status. Yerel bugün; ARRIVAL için CONFIRMED, DEPARTURE için açık CHECKED\_IN. UNION ALL; yalnızca beklenen bugünkü işlemler. |
| vw\_room\_operational\_status | hotel\_id, room\_id, room\_number, room\_type\_name, room\_status, last\_cleaned\_at, open\_cleaning\_task\_id. Hiç temizlenmeyen odalar LEFT JOIN ile de görünür. |
| vw\_reservation\_balance | reservation\_id, room\_amount, services\_amount, adjustments\_amount, total\_amount, net\_paid\_amount, balance\_amount. Önce alt tablolar ayrı gruplanır; hizmet×ödeme join'i ile tutarlar katlanmaz. |

İstanbul yerel bugünü SQL Server 2022'de `AT TIME ZONE 'Turkey Standard Time'` ile açıkça elde edilir; Java IANA `Europe/Istanbul` kullanır. Sunucunun yerel saatine göre GETDATE ile varsayım yapılmaz. View'lar repository'de SELECT ile okunur; Java'da tablolardan tekrar kurulmaz.

### 8.4 İndeksler

| Ad | Tablo / anahtar | Amaç |
| :---- | :---- | :---- |
| IX\_reservations\_room\_dates | reservations(room\_id,check\_in\_date,check\_out\_date) INCLUDE(status,hold\_expires\_at) | Çakışma/müsaitlik |
| IX\_reservations\_booker\_created | reservations(booker\_guest\_id,created\_at DESC) | Misafirin geçmişi |
| IX\_reservations\_expiry | reservations(hold\_expires\_at) INCLUDE(room\_id) WHERE status='PENDING' | Süresi dolanlar |
| IX\_guests\_email | guests(email) | E-posta araması |
| IX\_rooms\_number | rooms(room\_number) INCLUDE(room\_type\_id,status) | Oda numarası araması; otel filtresi join ile |
| IX\_season\_prices\_type\_dates | season\_prices(room\_type\_id,start\_date,end\_date) INCLUDE(nightly\_price,is\_active) | Gece fiyatı |
| IX\_payments\_operation\_date | payments(operation\_id,created\_at) INCLUDE(amount,entry\_type) | Bakiye/rapor |
| IX\_stays\_checkout | stays(actual\_check\_out\_at) INCLUDE(reservation\_id,actual\_check\_in\_at) | Açık stay/rapor |
| IX\_cleaning\_room\_completed | cleaning\_tasks(room\_id,completed\_at DESC) | Son temizlik |
| IX\_outbox\_pending | email\_outbox(status,next\_attempt\_at) | Bildirim kuyruğu |

Unique/PK indeksleri veri sözlüğündeki kurallarla ayrıca oluşturulur. Performans deneyi ayrı `AnadoluHotelsBenchmark` veritabanında yapılır; doğruluğu sağlayan unique indeksler geliştirme DB'sinde düşürülmez. En az 50.000 ek sentetik rezervasyon, sabit seed ve aynı sorgu parametreleri kullanılır. Seçilen **non-unique** arama indeksi olmadan/oluşturulduktan sonra 1 ısınma \+ 5 ölçüm; medyan elapsed/CPU ms ve logical reads raporlanır. `SET STATISTICS IO ON; SET STATISTICS TIME ON;` ve gerçek execution plan kullanılır. 800 satırda 0 ms görülmesi mümkündür; uydurma hızlanma yüzdesi yazılmaz. Cache temizleme/sunucu genel ayarı gerekmez.

### 8.5 Migration ve SQL dosyaları

| Dosya | İlk sahibi / oturum | İçerik |
| :---- | :---- | :---- |
| database/bootstrap.sql | Alp / 1 | Yoksa AnadoluHotels ve schema\_migrations oluşturur; var olan DB'yi silmez. Compatibility 160\. Ayrı admin bağlantısıyla çalışır. |
| database/migrations/V001\_\_catalog.sql | Efe / 2 | hotels, amenities, hotel\_amenities, hotel\_images, room\_types, rooms, season\_prices, guests, staff, users, extra\_services, payment\_methods, calendar\_dates; PK/FK/CHECK/unique'ler. |
| database/migrations/V002\_\_transactions.sql | Alp / 3 | reservations, reservation\_guests, reservation\_nights, room\_night\_locks, stays, stay\_services, stay\_adjustments, payment\_operations, payments, cleaning\_tasks, reviews, audit\_logs, email\_outbox. |
| database/migrations/V003\_\_reservation\_workflow.sql | Alp / 3 | Rezervasyon/envanter/audit/payment validation trigger'ları; hold, occupants, ödeme, expire, iptal, no-show ve availability procedure'leri; room/season validation \+ upsert procedure'leri. |
| database/migrations/V004\_\_stay\_workflow.sql | Efe / 6 | Stay/temizlik trigger'ları; check-in, hizmet, void, toplam, check-out, maintenance ve temizlik procedure'leri. |
| database/migrations/V005\_\_reports\_views\_indexes.sql | Alp / 7 | 3 view, aylık/dönem raporları, performans indeksleri. |
| database/security.sql | Alp / 5, Efe / 6 genişletir | Yerel uygulama rolüne gerekli SELECT/katalog CRUD/EXECUTE hakları; lifecycle tablolara doğrudan DML verilmez. Şifre dosyada bulunmaz. |
| database/seed/001\_catalog.sql | Efe / 2 | 4 otel, 12 oda tipi, 80 oda, yöntem, hizmet, olanak, personel ve takvim. |
| database/seed/002\_demo\_data.sql | Alp / 3 | Üretici çıktısı: 200+ misafir, 800 rezervasyon, geceler, ilişkili stay/hizmet/ödeme/temizlik; sonrasında bütünlük kontrolü. |
| database/tests/\*.sql | İlgili günlük sahip | Aşağıdaki kabul ve hata senaryoları; sentetik veri, ayrı test DB. |

`V001` uygulanmadan `V002`, ikisi olmadan workflow çalıştırılmaz. 13 Kasım checkpoint'inde V004/V005 henüz olmayabilir; daha sonra eklenir. Uygulanmış V dosyasının içeriği değiştirilmez. Hata fark edilirse sıradaki `V006__fix_<topic>.sql` gibi yeni migration eklenir; dosya adına ekip karar verir, aynı numarayı iki kişi kullanmaz.

`scripts/migrate.py`: Python 3 standard library ve yerel `sqlcmd` kullanır, dosyaları sırayla işler. Önce version/checksum sorgular; mevcut aynı checksum'u atlar, farklıysa durur. Her migration'ı tek sqlcmd bağlantısında `SET XACT_ABORT ON; BEGIN TRAN; GO ... GO; migration geçmişi INSERT; COMMIT` zarfıyla çalıştırır. `GO` batch sınırları CREATE PROCEDURE/TRIGGER'ın ilk statement kuralını korur. `sqlcmd -b` hatada nonzero döner; bağlantı kapanınca açık transaction rollback olur. Şifre SQLCMDPASSWORD ortamında, shell argümanında değil. Runner sessizce devam etmez. Seed sadece açık `--seed` seçeneğiyle; normal migration günlük veriyi resetlemez.

`scripts/generate_demo_data.py`: Python 3, harici paket gerektirmeyen deterministik üretici, seed=42, demo başlangıç parametresi `--base-date`. Gerçek posta/kimlik yok. Çakışmasız rezervasyonları oda başına sıralı tarihlerle üretir; geçmiş COMPLETED/NO\_SHOW/CANCELLED ve gelecekte CONFIRMED; PENDING demo kayıtları ayrıca göreli zamanla oluşturulur. V004 yokken stay satırları üretilmez; `--phase reservations` / `--phase full` ayrımı. Full seed ayrı boş test/demo DB'de çalışır, günlük geliştirme verisini üzerine yazmaz. Seed oturumunda actor=NULL/source=SEED; outbox gerçek gönderim üretmez. Seed sonrası count, gece sayısı, overlap, ödeme toplamı ve oda durumları SQL ile doğrulanır. Demo hesap hash'leri uygulamanın BCrypt üreticisiyle hazırlanır; SQL'e plaintext parola yazılmaz.

**Seed oluşturma sırası notu:** Geçmiş konaklamalar güncel tarih kontrolü yapan public procedure ile geriye dönük açılmaz. Ayrı, boş demo/test DB'sinde admin seed betiği geçmiş tarihli rezervasyon ve ödeme satırlarını doğru sırada oluşturur; stay insert/update ve son temizlik geçişlerini kronolojik uygular, sonra rezervasyonun nihai durumunu kurar. Full seed'de oda status trigger'ları açık kalır ve her oda bir sonraki kayıt öncesinde tutarlı duruma getirilir. Reservations-only fazında henüz olmayan konaklamaları COMPLETED diye etiketlemeyin; full faz fixture'ı sıfırdan kurar. Bütünlük kontrolü geçmeden seed tamamlandı sayılmaz.

## 9\. API ve frontend entegrasyon sözleşmesi

### 9.1 Genel biçim

Başarıda nesne doğrudan döner; liste `{ "items": [], "page": 0, "size": 20, "totalElements": 0 }`. Sayfalama 0 tabanlı, size 1..100. JSON alanları camelCase. Enum değerleri İngilizce büyük harf, ekrandaki çeviri Türkçe. Para JSON'da **string** (`"2500.00"`), ID number, tarih `YYYY-MM-DD`, olay zamanı `2026-11-07T12:00:00.000Z`. Frontend fiyatı hesaplayıp sunucuya doğru kabul ettiremez. Görsel URL'si API'den döner; frontend sabit filesystem yolu üretmez.

JWT `Authorization: Bearer <token>` ile, 60 dakika ömür. Frontend token'ı yalnızca sessionStorage'da tutar; 401'de girişe döner. Public endpoint'ler dışında login zorunlu; her sorgu ayrıca sahiplik/otel filtresi içerir. Logout yerel token temizliğidir; bu prototipte refresh token ve sunucu token iptal listesi yoktur. Kullanıcı pasifleştirmesi her istekte user aktiflik kontrolüyle hemen uygulanır. CORS yalnızca 5173 origin; bearer header yaklaşımında cookie oturumu kullanılmaz.

```json
{
  "timestamp": "2026-11-07T12:00:00.000Z",
  "status": 409,
  "code": "ROOM_UNAVAILABLE",
  "message": "Seçilen tarihler için uygun oda kalmadı.",
  "fieldErrors": [],
  "traceId": "sunucu-uretir"
}
```

| HTTP | Kod örnekleri |
| :---- | :---- |
| 400 | VALIDATION\_ERROR, INVALID\_DATE\_RANGE, CAPACITY\_EXCEEDED, PAYMENT\_AMOUNT\_MISMATCH |
| 401 | UNAUTHENTICATED, TOKEN\_EXPIRED |
| 403 | FORBIDDEN |
| 404 | NOT\_FOUND; başka misafirin/otelin nesnesi de dışarıya 404 |
| 409 | ROOM\_UNAVAILABLE, INVALID\_STATUS, VERSION\_CONFLICT, SEASON\_OVERLAP, DUPLICATE\_REVIEW, IDEMPOTENCY\_CONFLICT |
| 410 | HOLD\_EXPIRED |
| 500 | INTERNAL\_ERROR; SQL metni/stacktrace yanıtta yok |

SQL custom THROW 51001 çakışma, 51002 hold expiry, 51003 geçersiz durum, 51004 tutar, 51005 kapasite, 51006 sezon, 51007 yetki, 51008 sürüm, 51009 idempotency, 51010 veri doğrulama. Unique/deadlock hataları bağlama göre 409'a çevrilir; tüm SQL hatalarını “oda dolu” diye maskelemeyin.

### 9.2 Endpoint listesi

| Method ve yol (`/api/v1` sonrası) | Yetki | Request → response |
| :---- | :---- | :---- |
| POST /auth/register | Public | RegisterRequest → AuthResponse; misafir+kullanıcı tek transaction |
| POST /auth/login | Public | email,password → AuthResponse |
| GET /auth/me | Login | UserSummary |
| GET /hotels | Public | HotelSummary listesi |
| GET /hotels/{id} | Public | HotelDetail; olanak/görsel/iletişim dahil |
| GET /hotels/{id}/room-types | Public | RoomTypeResponse listesi |
| GET /availability | Public | hotelId,roomTypeId?,checkInDate,checkOutDate,partySize query → AvailabilityResponse |
| POST /reservations | GUEST/RECEPTION/ADMIN | CreateReservationRequest → ReservationResponse, 201 |
| PUT /reservations/{id}/occupants | Sahip/personel | OccupantsRequest → ReservationResponse |
| GET /reservations/{id} | Sahip/personel | ReservationResponse; yalnızca yetkili tarafın gerekli alanları |
| GET /me/reservations | GUEST | ReservationSummary sayfası; aktif/geçmiş status filtresi |
| POST /reservations/{id}/demo-payment | Sahip/personel | PaymentRequest → PaymentResult |
| POST /reservations/{id}/cancel | Sahip/personel | CancelRequest → CancellationResult |
| GET /payment-methods | Login | Aktif code/name listesi |
| GET /reception/daily-events | Personel | hotelId?,date? → EventResponse listesi; bugün için zorunlu view kullanılır |
| GET /reception/reservations | Personel | code?,status?,fromDate?,toDate?,page,size → sayfalı personel listesi |
| POST /reception/reservations/{id}/no-show | Personel | reason → ReservationResponse |
| POST /reception/reservations/{id}/check-in | Personel | boş body → StayResponse, 201 |
| GET /reception/stays/{id} | Personel | StayDetail ve BillResponse |
| GET /reception/stays/{id}/bill | Personel | BillResponse; procedure'den |
| GET /reception/extra-services | Personel | hotelId? → kendi otelinin aktif ExtraServiceResponse listesi |
| POST /reception/stays/{id}/services | Personel | extraServiceId,quantity → StayServiceResponse, 201 |
| POST /reception/stay-services/{id}/void | Personel | reason → StayServiceResponse |
| POST /reception/stays/{id}/check-out | Personel | CheckoutRequest → CheckoutResult |
| GET /reception/rooms | Personel | operasyon view'u, hotelId? |
| GET /reception/cleaning-tasks | Personel | hotelId?,status? → sayfalı liste |
| PUT /reception/cleaning-tasks/{id} | Personel | assignment/status/notes/version → CleaningTaskResponse |
| GET/POST /reception/housekeepers | Personel | kendi otelinin HOUSEKEEPING listesi / StaffRequest |
| PUT/DELETE /reception/housekeepers/{id} | Personel | StaffRequest / pasifleştirme; role/hotel değişmez |
| GET /reception/guests | Personel | q ile kontrollü kimlik/kod/e-posta araması; sonuç en fazla20, yalnızca kendi otel bağlantılı kişiler |
| POST /reception/guests | Personel | GuestRequest → GuestResponse; yeni telefon rezervasyonu sahibi için |
| GET/POST /admin/hotels | ADMIN | HotelRequest / HotelResponse |
| GET/PUT/DELETE /admin/hotels/{id} | ADMIN | HotelRequest / pasifleştirme |
| GET/POST /admin/room-types | ADMIN | hotelId query / RoomTypeRequest |
| GET/PUT/DELETE /admin/room-types/{id} | ADMIN | RoomTypeRequest / pasifleştirme |
| GET/POST /admin/rooms | ADMIN | hotelId query / RoomRequest |
| GET/PUT/DELETE /admin/rooms/{id} | ADMIN | RoomRequest / pasifleştirme |
| POST /admin/rooms/{id}/maintenance | ADMIN | inMaintenance,version → RoomResponse |
| GET/POST /admin/season-prices | ADMIN | roomTypeId query / SeasonPriceRequest |
| GET/PUT/DELETE /admin/season-prices/{id} | ADMIN | SeasonPriceRequest / pasifleştirme |
| GET/POST /admin/extra-services | ADMIN | hotelId query / ExtraServiceRequest |
| GET/PUT/DELETE /admin/extra-services/{id} | ADMIN | ExtraServiceRequest / pasifleştirme |
| GET/POST /admin/staff | ADMIN | hotelId query / StaffRequest |
| GET/PUT/DELETE /admin/staff/{id} | ADMIN | StaffRequest / pasifleştirme |
| POST /admin/staff/{id}/account | ADMIN | email,password,role → UserSummary; görev/rol uyumu |
| GET /admin/reports/monthly | ADMIN | hotelId?,year,month → MonthlyReportResponse |
| GET /admin/reports/period | ADMIN | hotelId?,fromDate,toDate → PeriodReportResponse |
| GET /admin/audit-logs | ADMIN | tableName?,recordId?,page,size → sansürlü liste |
| PUT /admin/hotels/{id}/amenities | ADMIN | amenityIds\[\] → HotelDetail |
| POST /admin/hotels/{id}/images | ADMIN | multipart file,altText,isCover,sortOrder → ImageResponse |
| PUT /admin/hotel-images/{id} | ADMIN | altText,isCover,sortOrder → ImageResponse |
| DELETE /admin/hotel-images/{id} | ADMIN | 204; metadata/dosya güvenli silme |
| GET /hotels/{id}/reviews | Public | görünür ReviewResponse listesi |
| POST /reservations/{id}/review | Sahip GUEST | rating,comment → ReviewResponse, 201 |
| PUT /admin/reviews/{id}/visibility | ADMIN | isVisible,version → ReviewResponse |

GET liste, POST oluşturma, PUT tam form güncelleme, DELETE pasifleştirme anlamındadır. DELETE başarılıysa 204\. Güncellemede resource id path'ten gelir; istemci body'de hotel/role değiştirerek yetki aşamaz. Katalogların kullanılmayan kayıtlarını da pasifleştirerek tek davranış koruyun. Olanak kataloğu başlangıç seed'idir; bu sürümde ayrıca olanak türü CRUD ekranı gerekmez. payment\_methods de seed listesidir; yeni yöntem migration ile eklenebilir.

### 9.3 DTO alan sözleşmeleri

SQL veri sözlüğü ile aşağıdaki alanlar birebir eşleştirilir. Tablodaki `?` nullable, diğerleri zorunlu. PUT katalog formlarında `version` zorunludur; POST'ta yoktur. Backend DTO'ları record olabilir; JPA entity'leri response olarak döndürülmez.

| Şema | Alanlar |
| :---- | :---- |
| GuestRequest | firstName,lastName,documentType,documentCountry,documentNumber,birthDate,phone?,email? |
| RegisterRequest | GuestRequest'in tüm alanları \+ email zorunlu, phone zorunlu, password (10..72 ASCII karakter; BCrypt bayt sınırı korunur) |
| AuthResponse | accessToken,tokenType="Bearer",expiresIn=3600,user:UserSummary |
| UserSummary | id,email,role,guestId?,staffId?,hotelId?,displayName |
| GuestResponse | id \+ GuestRequest alanları; yalnızca yetkili personel/kayıt sahibi görünümünde |
| HotelRequest | code,name,city,address,phone,contactEmail,description,isActive,version?; saat/timezone bu prototipte sabit, formda değişmez |
| HotelSummary | id,code,name,city,coverImageUrl?,averageRating?,reviewCount |
| HotelDetail | HotelSummary \+ address,phone,contactEmail,description,timezone,checkInTime,checkOutTime,amenities\[{id,code,name,iconKey}\],images\[ImageResponse\] |
| ImageResponse | id,url,altText,isCover,sortOrder |
| RoomTypeRequest | hotelId,code,name,capacity,description,basePrice,isActive,version? |
| RoomTypeResponse | id \+ RoomTypeRequest alanları; version dolu |
| AvailabilityResponse | hotelId,checkInDate,checkOutDate,partySize,serverTime,options\[{roomTypeId,roomTypeName,capacity,availableCount,roomAmount,nights\[{nightDate,unitPrice}\]}\]; physical room id/numarası yok |
| RoomRequest | roomTypeId,roomNumber,floorNumber,openedOn,isActive,version?; status ayrı operasyon endpoint'iyle |
| RoomResponse | id,hotelId,roomTypeId,roomTypeName,roomNumber,floorNumber,openedOn,status,isActive,version,lastCleanedAt? |
| SeasonPriceRequest | roomTypeId,name,startDate,endDate,nightlyPrice,isActive,version? |
| SeasonPriceResponse | id \+ SeasonPriceRequest alanları; version dolu |
| ExtraServiceRequest | hotelId,code,name,unitPrice,isActive,version? |
| ExtraServiceResponse | id \+ ExtraServiceRequest alanları; version dolu |
| StaffRequest | hotelId?,firstName,lastName,jobTitle,phone?,hireDate,isActive,version? |
| StaffResponse | id \+ StaffRequest alanları; version dolu |
| CreateReservationRequest | roomTypeId,checkInDate,checkOutDate,partySize,bookerGuestId?; GUEST için bookerGuestId alınmaz, token'dan bulunur; personelde zorunlu |
| OccupantsRequest | occupants:\[GuestRequest\]; tam listeyi değiştirir |
| ReservationSummary | id,reservationCode,hotelId,hotelName,roomTypeName,checkInDate,checkOutDate,partySize,status,roomAmount |
| ReservationResponse | ReservationSummary \+ holdExpiresAt,serverTime,confirmedAt?,createdAt,nights\[{nightDate,unitPrice}\],occupants\[{position,firstName,lastName,documentType,documentCountry,documentNumber,birthDate}\],version; roomNumber yalnızca personel görünümünde |
| PaymentRequest | idempotencyKey,parts\[{methodCode,amount}\]; expected total istemciden alınmaz |
| PaymentResult | reservationId,status,operationId,paidAmount,netPaidAmount,confirmedAt,isDemo=true |
| CancelRequest | reason,idempotencyKey |
| CancellationResult | reservationId,status,refundAmount,netPaidAmount,isDemo=true |
| StayResponse | id,reservationId,hotelId,roomNumber,actualCheckInAt,actualCheckOutAt? |
| StayServiceResponse | id,stayId,extraServiceId,serviceName,quantity,unitPrice,lineTotal,status,servedAt |
| BillResponse | stayId,reservationId,roomAmount,servicesAmount,adjustmentsAmount,totalAmount,chargedAmount,refundedAmount,netPaidAmount,balanceAmount; ayrıca nights\[\],services\[\],adjustments\[\],payments\[\] satır detayları |
| CheckoutRequest | lateCheckout,idempotencyKey,parts\[{methodCode,amount}\] |
| CheckoutResult | stayId,reservationId,reservationStatus=COMPLETED,roomStatus=CLEANING,actualCheckOutAt,bill:BillResponse,isDemo=true |
| CleaningTaskResponse | id,hotelId,roomId,roomNumber,assignedStaffId?,assignedStaffName?,status,notes?,createdAt,startedAt?,completedAt?,version |
| EventResponse | hotelId,reservationId,reservationCode,roomNumber,bookerName,eventType,plannedAt,reservationStatus |
| ReviewResponse | id,rating,comment,authorDisplayName,createdAt; admin görünümünde isVisible,version |
| MonthlyReportResponse | hotelId?,year,month,occupiedRoomNights,capacityRoomNights,occupancyRatePercent,netCollectedAmount,stayRevenueAmount,cancellationCount,reservationCount,cancellationRatePercent |
| PeriodReportResponse | fromDate,toDate,summary,roomTypeRevenue\[{roomTypeId,roomTypeName,netCollectedAmount}\],topServices\[{extraServiceId,serviceName,quantity,totalAmount}\],monthlySeries\[{year,month,occupancyRatePercent,netCollectedAmount}\] |

API hatasında hiçbir ödeme başarılı gibi gösterilmez. Frontend 410'da süre bitti ekranı ve yeniden arama linki; 409 oda doluysa yeni arama; 401 girişe dönüş; 403 yetkisiz ekranı gösterir. İşlem sürerken buton kilidi bulunur; asıl tekrar koruması sunucudaki idempotency'dir.

### 9.4 Örnek uçtan uca çağrılar

```json
// POST /api/v1/reservations — GUEST
{"roomTypeId":1,"checkInDate":"2026-11-28","checkOutDate":"2026-11-30","partySize":2}

// PUT /api/v1/reservations/101/occupants
{"occupants":[
  {"firstName":"Demo","lastName":"Bir","documentType":"PASSPORT","documentCountry":"TR","documentNumber":"TEST-P001","birthDate":"2000-01-01","phone":null,"email":null},
  {"firstName":"Demo","lastName":"İki","documentType":"PASSPORT","documentCountry":"TR","documentNumber":"TEST-P002","birthDate":"2001-01-01","phone":null,"email":null}
]}

// POST /api/v1/reservations/101/demo-payment — tutar API teklifinden alınır
{"idempotencyKey":"35fbfe91-1486-4f79-8dbf-6565879a9f60","parts":[
  {"methodCode":"CARD","amount":"4000.00"},
  {"methodCode":"CASH","amount":"1000.00"}
]}

// POST /api/v1/reception/stays/51/check-out — 600 TRY kalan hizmet bedeli örneği
{"lateCheckout":false,"idempotencyKey":"9760e103-52ae-4a28-9c60-313f64e0ceba","parts":[{"methodCode":"CARD","amount":"600.00"}]}
```

Örnek ID ve tutarlar sadece biçimi gösterir; gerçek akışta önce API'den gelen id/tutar kullanılır. Örneklerin tarihleri geçtiğinde demo verisi `--base-date` ile güncellenir. Yorum içeren bu gösterim tek bir JSON dosyası değildir; Postman'a her body ayrı aktarılır.

## 10\. Raporların kesin tanımları

Rapor tarih aralığı `[fromDate,toDate)`; en fazla 366 gün. hotelId yoksa ADMIN dört otelin toplamını alır. Grafikler yalnızca API sayılarını çizer.

| Ölçüm | Tanım |
| :---- | :---- |
| Fiziksel kapasite oda-gece | Her takvim gecesinde `opened_on <= gece` olan fiziksel oda sayılarının toplamı. Pasif/bakım odaları fiziksel kapasitede kalır; bu prototipte fiziksel oda kaldırma yoktur. Böylece güncel temizlik/pasiflik geçmiş raporu değiştirmez. Satılabilir kapasiteye göre düzeltilmiş ticari doluluk ayrı bir özellik olurdu. |
| Dolu oda-gece | Gerçek check-in/out aralığıyla kesişen konaklama geceleri; çıkış günü gece sayılmaz. Açık stay için raporun otel yerel bugünü dahil, en fazla planlanan son geceye kadar sayılır. Aynı oda/gece DISTINCT; iptal/no-show/PENDING sayılmaz. Erken çıkanın kullanılmayan geceleri dolu sayılmaz. |
| Doluluk % | dolu oda-gece / fiziksel kapasite oda-gece ×100; payda0 ise0. Yuvarlama2 basamak. |
| Net tahsilat | Ödeme olayının created\_at'ı tarih aralığında olan CHARGE − REFUND. Gelecekteki rezervasyon ön ödemesi alındığı günün tahsilatıdır. |
| Konaklama geliri | Aralıkta actual\_check\_out\_at olan tamamlanmış konaklamaların snapshot oda \+ ACTIVE hizmet \+ geç çıkış toplamı. Erken çıkışta iadesiz tutar anlaşma gereği korunur. İptalden elde tutulan tutar bu ölçüme konaklama geliri diye eklenmez. |
| Oda tipine göre gelir | Aralıktaki net tahsilatın rezervasyonun oda tipine göre gruplanması; ek hizmet ödemeleri de o rezervasyonun tipine bağlanır. Ekran etiketi “Oda tipine göre net tahsilat”. |
| En çok kullanılan hizmet | Aralıkta served\_at olan ACTIVE tüketimlerin quantity toplamı; eşitte code. Tutar işlem anındaki fiyatla. |
| İptal oranı | Aralıkta planlanan girişi olan, PENDING/EXPIRED olmayan rezervasyonlardan CANCELLED sayısı / bu kohortun toplamı ×100. NO\_SHOW ayrı sayılır, iptal değildir. Payda0 ise0. |

Konaklama toplamı ve tahsilat farklı zaman temellerine sahiptir; tek bir “gelir” rakamıyla eşitmiş gibi gösterilmez. İade gerçekleştiği gün tahsilatı azaltır; önceki ayın nakit hareketi geriye dönük değiştirilmez. Tarih ve timezone dönüşümleri bütün raporlarda aynıdır.

## 11\. Dosya ağacı, içerik ve sahiplik

**Bu bölüm dosya üretim talimatıdır.** Aşağıdaki dosyalar bu belgeyle birlikte otomatik oluşturulmuş sayılmaz. Mevcut depodaki eski kod planın dayanağı değildir; başlangıçta yeni yapıyla ilişkisi incelenir. Eski dosyaları otomatik silmek yerine gereksiz olanları ilk PR'da açıkça değerlendirin. Git geçmişini sıfırlamayın.

### 11.1 Kök ve yardımcı dosyalar

| Yol | Sahip | İçerik |
| :---- | :---- | :---- |
| README.md | Alp 7 Kasım, Efe son teslim | Amaç, dört otel, teknolojiler, kurulum linki, çalıştırma/test komutları, demo hesapların nasıl hazırlanacağı, ekran/video linki |
| .gitignore | Alp | .env\*, \!.env.example, target/, node\_modules/, dist/, runtime/, MSSQL volume/backup'ları, IDE yerel ayarları ve macOS metadata'sı; kaynak/lock dosyaları hariç tutulmaz |
| .env.example | Alp | Değişken adları ve açıklama, gerçek secret yok |
| .github/pull\_request\_template.md | Alp | Değişiklik, migration, çalıştırılan test, örnek API, ekran, bilinen eksik ve inceleyen |
| .github/workflows/ci.yml | Alp 7 Kasım, Efe 29 Kasım frontend adımı | Java21 backend build/unit test; frontend ortaya çıktığında npm ci/build. MSSQL integration testi ayrı yerel koşu, CI'da çalışmış gibi gösterilmez |
| scripts/migrate.py | Alp | Bölüm 8.5 migration runner; exit code, checksum ve sqlcmd hata kontrolü |
| scripts/generate\_demo\_data.py | Alp | Bölüm 8.5 deterministik örnek veri üreticisi; reservations/full fazları |
| scripts/run-local.sh | Alp | Mac/Linux ortam kontrolleri ve backend/frontend için iki terminalde çalıştırılacak komutları yazdırır; gizli değer basmaz |
| scripts/run-local.ps1 | Efe | Windows karşılığı; mvnw.cmd ve npm komutları |
| docs/project-contract.md | Alp | Bu belgenin depodaki kopyası; tek teknik referans |
| docs/setup.md | Alp, Efe Windows kısmı | Gerçek sürüm çıktıları, MSSQL bağlantısı, boş kurulum, migration/seed, Gmail açma, sorun giderme |
| docs/handover.md | Her oturumun sahibi | Tarih, tamamlanan dosyalar, migration sürümü, kontroller, açık hata, sıradaki kişinin ilk komutu |
| docs/decisions.md | İlgili değişikliği yapan | Tarihli karar/değişiklik ve bütün katmanlara etkisi |
| docs/er-diagram.mmd | Alp | 27 tablonun tamamı, PK/FK/null ilişkileri |
| docs/normalization.md | Alp | 1NF/2NF/3NF; ara tablolar, oda/hotel zinciri, fiyat snapshot gerekçesi |
| docs/test-report.md | Alp, Efe son koşu ekler | Gerçekte çalıştırılmış testler; tarih, yerel ortam, beklenen/gerçek, kanıt ve eksikler |
| docs/index-benchmark.md | Alp | Gerçek ölçümler, SQL planları, satır sayısı ve sorgu parametreleri |
| docs/demo-script.md | Efe | Sunum akışı, video sırası, iki kişinin anlatacağı konular |
| docs/final-report.md | Alp taslak, Efe bütünleme | Ders raporu: amaç, ER, 3NF, SQL nesneleri, API, test, indeks, katkı, sınırlamalar, video |
| docs/delivery-checklist.md | Efe | P0/P1/P2 için tamamlandı/eksik, teslim dosyaları, repo SHA/video adresi |
| postman/AnadoluHotels.postman\_collection.json | Alp 25 Kasım, Efe 30 Kasım sonlar | Ortamdan id/token alarak uçtan uca istekler, olumlu/olumsuz testler |
| postman/local.postman\_environment.json | Alp | baseUrl, sentetik hesap bilgisi yer tutucuları; gerçek secret/token yok |

### 11.2 Backend temel dosyalar

Kök: `backend/`. Java kökü: `backend/src/main/java/com/anadoluhotels/`. Aşağıdaki Java yolları bu köke göredir.

| Yol | İlk sahibi | İçerik |
| :---- | :---- | :---- |
| backend/pom.xml | Alp / 1 | Boot parent4.1.2, Java21, WebMVC, JPA, JDBC, Validation, Security, OAuth2 Resource Server/Jose, SQL Server JDBC, Mail, Actuator, springdoc3.2.0 ve test bağımlılıkları. Maven BOM'ın yönettiği sürümleri ayrıca sabitlemeyin |
| backend/mvnw, backend/mvnw.cmd, backend/.mvn/wrapper/maven-wrapper.properties | Alp / 1 | Initializr/Maven Wrapper üretimi; iki OS aynı build |
| HotelManagementApplication.java | Alp / 1 | @SpringBootApplication, @EnableScheduling |
| config/ClockConfig.java | Alp / 1 | UTC Clock bean; testlerde sabit saat inject edilebilir |
| config/WebConfig.java | Alp / 1 | Tek origin CORS; upload dizini için kontrollü statik resource mapping |
| config/OpenApiConfig.java | Alp / 1 | Başlık/sürüm ve BearerAuth tanımı |
| config/SecurityConfig.java | Alp / 1, Efe / 4 devralır | İlk gün yalnızca health public, diğer yollar default deny. 13 Kasım'da public katalog/auth yolları, JWT/default authenticated, method security, BCrypt, 401/403 JSON ile tamamlanır |
| config/JwtConfig.java | Efe / 4 | Nimbus encoder/decoder, HS256 sabit algoritma, issuer/audience/expiry kontrolü |
| config/DemoAccountInitializer.java | Efe / 4 | Yalnızca explicit `demo` profili ve yerel DB: seed personeline karşılık1 ADMIN/4 RECEPTION, en az1 GUEST hesabını BCrypt ile idempotent oluşturur. Parolalar yerel ortamdan alınır; uygulama logunda/repoda gerçek şifre yok |
| common/ApiError.java | Alp / 1 | Bölüm9 hata biçimi |
| common/GlobalExceptionHandler.java | Alp / 1; Efe4 ve Alp5 eşlemeleri ekler | Validation, notfound, concurrency, SQL custom hata eşlemesi; hassas veri basmaz |
| common/PageResponse.java | Alp / 1 | items/page/size/totalElements generic record |
| common/DomainException.java | Alp / 1 | code, HTTP status ve kullanıcı mesajı |
| common/DomainEnums.java | Alp / 1 | Role, ReservationStatus, RoomStatus, CleaningStatus, PaymentEntryType, PaymentOperationType, DocumentType, JobTitle, ServiceStatus enum'ları |
| security/CurrentUserService.java | Efe / 4 | JWT sub'dan users/staff/guest çözümlemesi; aktiflik, sahiplik, otel kapsamı |
| security/HotelAuthorization.java | Efe / 4 | ADMIN/all, RECEPTION/own, GUEST/own kuralları; DTO body rolünden karar vermez |
| repository/ProcedureExecutor.java | Alp / 5 | JdbcTemplate/SimpleJdbcCall, named parameters/resultset dönüşümü, actor session temizleme, BigDecimal/date UTC mapping; ortak altyapı |
| controller/HealthController.java | Alp / 1 | /api/v1/health basit UP; credentials/version/DB ayrıntısı yok. DB hazır kontrolü ayrı yerel test |
| backend/src/main/resources/application.yml | Alp / 1; Efe / 8 mail ayarı | DB env, ddl-auto validate, port8080, UTC JDBC ayarı, mail timeouts, uploads, cors. SQL logları default kapalı |
| backend/src/main/resources/application-test.yml | Efe / 4 | Ayrı AnadoluHotelsTest bağlantısı; mail kapalı; prod/development DB'ye test koşmaz |

İlk gün DB tabloları henüz yokken yalnızca health/build hedeflenir; API hazırmış gibi sahte iş yanıtı üretilmez. Default Spring Security'nin health endpoint'ine401 vermemesi için Alp başlangıç SecurityConfig'ini açıkça oluşturur; yalnızca health public, diğer yollar denyAll olur. Efe 13 Kasım'da bu dosyayı devralıp gerçek JWT/rol politikasını tamamlar. Feature tamamlanınca ilgili entegrasyon testi devreye girer.

### 11.3 Entity dosyaları — SQL veri sözlüğüyle birebir

`entity/` altında her ad ayrı `.java` dosyasıdır. Efe 9 Kasım'da katalog grubunu, Alp 11 Kasım'da işlem grubunu üretir. JPA ilişkileri LAZY; entity'den JSON serialize edilmez. FK alanı ya entity ilişkisiyle ya scalar id ile tek yazılabilir mapping'dir; aynı sütun iki kez yazılabilir tanımlanmaz.

| Sahip | Tam sınıf adları |
| :---- | :---- |
| Efe / 2 | Hotel.java, Amenity.java, HotelAmenity.java, HotelImage.java, RoomType.java, Room.java, SeasonPrice.java, Guest.java, Staff.java, User.java, ExtraService.java, PaymentMethod.java |
| Alp / 3 | Reservation.java, ReservationGuest.java, ReservationNight.java, RoomNightLock.java, Stay.java, StayService.java, StayAdjustment.java, PaymentOperation.java, Payment.java, CleaningTask.java, Review.java, AuditLog.java, EmailOutbox.java |
| Efe / 2 — entity/id/ | HotelAmenityId.java: hotelId+amenityId; Serializable @Embeddable |
| Alp / 3 — entity/id/ | ReservationGuestId.java, ReservationNightId.java, RoomNightLockId.java: bölüm7 birleşik PK alanları; Serializable @Embeddable |

`calendar_dates` ve `schema_migrations` için entity gerekmez. Entity alan adları snake\_case sütunlarına açık @Column ile eşlenir. Audit/payment/reservation/stay gibi lifecycle entity'leri SQL üzerinden yönetilir; bunlar için save/delete çağrısı kullanılmaz. `rowversion` byte\[\] @Version eşlemesi SQL Server dialect'iyle doğrulanır; işe yaramayan mapping yerine işlem procedure'ünde expected binary karşılaştırması yapılır. Sürüm kontrolünü kaldırıp sorunu gizlemeyin.

### 11.4 Modül dosyaları — dört katman ve DTO'lar

| Modül / sahibi | Dosyalar | İçerik |
| :---- | :---- | :---- |
| Auth — Efe / 4 | controller/AuthController.java; service/AuthService.java; repository/UserRepository.java; repository/GuestRepository.java; dto/AuthDtos.java | register/login/me; BCrypt, JWT; public signup her zaman GUEST. AuthDtos içinde bölüm9 Auth/Register/Login/UserSummary/GuestRequest kayıtları |
| Catalog — Efe / 4 | controller/HotelController.java; controller/AdminCatalogController.java; service/CatalogService.java; repository/HotelRepository.java; repository/RoomTypeRepository.java; repository/RoomRepository.java; repository/SeasonPriceRepository.java; repository/ExtraServiceRepository.java; dto/CatalogDtos.java | Otel/oda/tip/sezon/hizmet CRUD; Room/Season yazması güvenli procedure'lere gider; diğer CRUD'da @Transactional \+ version. CatalogDtos bölüm9 katalog request/response kayıtları |
| Staff — Efe / 4, /6 operasyon yetkisi | controller/StaffController.java; service/StaffService.java; repository/StaffRepository.java; dto/StaffDtos.java | Yönetici personel+hesap, resepsiyon yalnızca kendi housekeeping; son admin'in kapatılmasını engelleme |
| Reservation — Alp / 5 | controller/AvailabilityController.java; controller/ReservationController.java; controller/PaymentMethodController.java; service/ReservationService.java; repository/ReservationQueryRepository.java; repository/ReservationProcedureRepository.java; dto/ReservationDtos.java | Arama, hold, occupants, ödeme, iptal, geçmiş; idempotency hash; bölüm9 DTO'lar. PaymentMethodController aktif yöntemleri SQL SELECT ile verir |
| Expiry — Alp / 5 | job/ReservationExpiryJob.java | Dakikada bir expire procedure; uygulama açılışında ilk temizlik; clock/server saati testi |
| Stay — Efe / 6 | controller/StayController.java; service/StayService.java; repository/StayProcedureRepository.java; dto/StayDtos.java | Check-in, hesap, tüketim, void, check-out; kalan bakiye ve transaction SQL'de |
| Operations — Efe / 6 | controller/ReceptionController.java; service/ReceptionService.java; repository/OperationsQueryRepository.java; dto/OperationsDtos.java | Günlük view, personel rezervasyon/misafir arama, temizlik listesi/güncelleme, oda durum view'u, hizmet kataloğu, no-show |
| Reporting — Alp / 7 | controller/ReportController.java; service/ReportService.java; repository/ReportProcedureRepository.java; controller/AuditController.java; repository/AuditQueryRepository.java; dto/ReportDtos.java | Aylık/dönem procedure'lerini çağırır; resultset'leri bölümlere ayırır; ADMIN kontrolü |
| Content — Efe / 8 | controller/HotelContentController.java; service/HotelContentService.java; repository/HotelContentRepository.java; service/FileStorageService.java; dto/ContentDtos.java | Görsel/olanak işlemleri, rastgele dosya adı ve tip/boyut/path doğrulama |
| Review — Efe / 8 | controller/ReviewController.java; service/ReviewService.java; repository/ReviewRepository.java | Tek yorum, tamamlanmış ve sahiplik; public sansürlü görünüm; ContentDtos içine Review DTO'ları |
| Mail — Efe / 8 | service/ReservationMailService.java; repository/EmailOutboxRepository.java; job/EmailOutboxJob.java; backend/src/main/resources/templates/reservation-confirmed.txt | Outbox claim/send/retry; SMTP hata izolasyonu; şablonda kod/otel/tarih/tutar/demo etiketi, kimlik numarası yok |

DTO container dosyaları iç içe `public record` tanımları barındırır; yeni her DTO için bağımsız dosya üretmek zorunda değilsiniz. Katmanlar arasında adlar değişmez. Her Controller yalnızca doğrulama/HTTP/servis çağrısı; Service iş akışı/yetki; Repository SQL/JPA; Entity kalıcılık eşlemesi yapar. SQL transaction kurallarını Controller'a taşımayın.

### 11.5 Frontend dosyaları

`frontend/` kökünde `package.json`, `package-lock.json`, `index.html`, `vite.config.ts`, `tsconfig.json`, `tsconfig.app.json`, `tsconfig.node.json`, `.nvmrc` (=24), `.env.example` bulunur. İlk sahibi Alp / 9\. Efe / 10 bu ortak altyapının sürümlerini değiştirmez. TypeScript strict; Vite port5173 sabit (`strictPort=true`). Aşağıdaki yollar `frontend/src/` altındadır.

| Sahip | Dosyalar | İçerik |
| :---- | :---- | :---- |
| Alp / 9 | main.tsx, App.tsx, router/AppRoutes.tsx | Uygulama girişi, public/guest/reception/admin route'ları; 29 Kasım'da AppRoutes sahipliği Efe'ye devredilir |
| Alp / 9 | api/client.ts, api/types.ts | Tek fetch istemcisi; baseURL, Bearer, ApiError, 401; bölüm9 tüm TypeScript tipleri, string money |
| Alp / 9 | api/auth.ts, api/hotels.ts, api/reservations.ts | İlgili endpoint fonksiyonları; component içinde URL kopyalama yok |
| Alp / 9 | auth/AuthProvider.tsx, auth/RequireRole.tsx | SessionStorage oturum, /me, rol koruması; gerçek yetki backend'de |
| Alp / 9 | components/Button.tsx, FormField.tsx, DataTable.tsx, Money.tsx, StatusBadge.tsx, ErrorNotice.tsx, LoadingState.tsx, EmptyState.tsx, ConfirmDialog.tsx | Paylaşılan Türkçe erişilebilir form/tablo/geri bildirim bileşenleri |
| Alp / 9 | layouts/PublicLayout.tsx, layouts/GuestLayout.tsx | Otel gezinme, giriş/profil, rezervasyonlarım |
| Alp / 9 | pages/public/HomePage.tsx, HotelPage.tsx, AvailabilityPage.tsx, LoginPage.tsx, RegisterPage.tsx | 4 otel, tanıtım/olanak/iletişim/galeri/yorum; arama ve kayıt/giriş |
| Alp / 9 | pages/guest/BookingPage.tsx, DemoPaymentPage.tsx, MyReservationsPage.tsx, ReservationDetailPage.tsx, ReviewPage.tsx | Hold+kişiler, serverTime tabanlı sayaç, split demo ödeme, iptal/iade sonucu ve yorum |
| Alp / 9 | styles/tokens.css, styles/global.css, styles/components.css | Lacivert/krem/bakır şehir oteli görsel dili; mobilde tek sütun, masaüstü kart/tablo; focus/kontrast |
| Efe / 10 | api/reception.ts, api/admin.ts, api/reports.ts, api/content.ts | Bölüm9 operasyon/yönetici/rapor/içerik endpoint fonksiyonları |
| Efe / 10 | layouts/StaffLayout.tsx | Resepsiyon ve yönetici menüsü; yöneticide otel filtresi, resepsiyonda sabit otel |
| Efe / 10 | pages/reception/DashboardPage.tsx, ReservationsPage.tsx, StayPage.tsx, RoomsPage.tsx, CleaningPage.tsx, HousekeepersPage.tsx | Günlük view, misafir adına rezervasyon, check-in/out/hesap/hizmet/void, oda durumu, temizlik ve görevli yönetimi |
| Efe / 10 | components/admin/CrudPanel.tsx, CatalogForms.tsx | Aynı CRUD kalıbını paylaşan typed tablolar/formlar; sunucu alan adları korunur |
| Efe / 10 | pages/admin/HotelsPage.tsx, RoomTypesPage.tsx, RoomsPage.tsx, SeasonPricesPage.tsx, ExtraServicesPage.tsx, StaffPage.tsx | Zorunlu CRUD ve personel hesap açma; version taşıma |
| Efe / 10 | pages/admin/HotelContentPage.tsx, ReportsPage.tsx, ReviewsPage.tsx, AuditPage.tsx | Görsel/olanak, API'den Recharts grafikler, yorum gizleme, işlem geçmişi |
| Efe / 10 | router/AppRoutes.tsx | 28 Kasım'da hazırlanan route sözleşmesini gerçek staff sayfalarına bağlar; Alp aynı gün bu dosyayı değiştirmez |

Aynı isimli RoomsPage farklı klasörlerde olabilir. Sayfa component'leri Türkçe etiket kullanır; kod İngilizcedir. Frontend maket verisiyle tamamlandı sayılmaz: veriler SQL'e kadar gerçek API'den gelir. Seed görselleri için harici URL bağımlılığı yerine yerel placeholder kullanılabilir. AI görsel üretimi bu planın çalışması için şart değildir.

### 11.6 Test dosyaları

| Yol | Sahip | Kapsam |
| :---- | :---- | :---- |
| database/tests/01\_schema\_and\_seed.sql | Alp / 3, /11 full | PK/FK/unique/CHECK, otel başına sayımlar, gece fiyatı ve seed çakışmasızlığı |
| database/tests/02\_reservation\_overlap.sql | Alp / 3 | Doğrudan SQL ve iki session yarış senaryosu; bitiş=giriş sınırı |
| database/tests/03\_pricing\_expiry\_cancel.sql | Alp / 5 | Sezon geçişi, snapshot, tam30dk,24saat eşikleri, iade/idempotency |
| database/tests/04\_checkout\_rollback.sql | Efe / 6 | Başarı ve son aşamada kasıtlı hata sonrası bütün kayıtların önceki hali |
| database/tests/05\_reports\_views.sql | Alp / 7 | Önceden hesaplanmış küçük fixture ile rapor/view doğruluğu |
| database/tests/06\_permissions.sql | Efe / 8 | Uygulama hesabı direkt lifecycle DML yapamıyor, EXECUTE yapabiliyor |
| database/benchmark/index\_comparison.sql | Alp / 11 | Ayrı benchmark DB, aynı sorgu/indeks öncesi sonrası |
| backend/src/test/java/com/anadoluhotels/AuthIntegrationTest.java | Efe / 4 | Register/login/401/403 ve rol yükseltme denemesi |
| backend/src/test/java/com/anadoluhotels/ReservationIntegrationTest.java | Alp / 5 | Hold/öde/expire/cancel ve başka misafire erişim |
| backend/src/test/java/com/anadoluhotels/CheckoutIntegrationTest.java | Efe / 6 | Ek hizmet \+ split ödeme \+ rollback \+ tekrar istek |
| backend/src/test/java/com/anadoluhotels/ReportIntegrationTest.java | Alp / 7 | Procedure/view çağrısı ve sabit fixture sonuçları |
| backend/src/test/java/com/anadoluhotels/ContentIntegrationTest.java | Efe / 8 | Yanlış dosya türü, yetkisiz yorum, mail kapalı/SMTP hata izolasyonu |

Testler gerçek MSSQL test DB'de koşar; H2 ile MSSQL trigger'ının doğrulandığı iddia edilmez. Maven `-Psql-it` profili bu integration testlerini açar; normal unit/build testi veritabanı gerektirmez. Bu dosyalar `@Tag("sql-it")` alır: varsayılan Surefire ayarı bu etiketi dışlar, sql-it profili dahil eder; pom.xml bunu tanımlar. Testler paylaşılan development DB'yi temizlemez. Test verisi/tablolarını kuran explicit test fixture gerekir; olmayan prosedüre çağrı yapıp “skip” olan test başarı kanıtı sayılmaz.

## 12\. Gün gün takvim

Her oturum hedef 150 dakika: 15 dk önceki işi anlama ve güncel main, 90 dk dar kapsamlı geliştirme/AI ile üretim, 25 dk çalıştırma/doğrulama, 15 dk commit/PR/inceleme, 5 dk handover. 2 saatlik günlerde geliştirme bölümü 60 dakikadır. Takılan iş sonraki güne gizlice eklenmez; handover'a yazılır ve öncelik değiştirilir. Ortak kısa review aynı gün 5–10 dakika olabilir; bunlar ek tam geliştirme günü sayılmaz. Vize haftasında review dahil çalışma yoktur.

| Oturum | Tarih / gün | Kişi | Ana teslim | Commit mesajı |
| :---- | :---- | :---- | :---- | :---- |
| 1 | 7 Kasım Cumartesi | Alp | Yerel kurulum, temel repo/backend, teknik sözleşme | `chore: establish project contract and local setup` |
| 2 | 9 Kasım Pazartesi | Efe | Katalog şeması ve verisi, katalog entity'leri | `feat(db): add hotel catalog schema and seed` |
| 3 | 11 Kasım Çarşamba | Alp | İşlem tabloları, rezervasyon SQL akışı ve çakışma | `feat(db): implement reservation workflow and inventory guard` |
| 4 | 13 Kasım Cuma | Efe | JWT, katalog/personel API, vize öncesi checkpoint | `feat(api): add authentication and catalog management` |
| — | **14–20 Kasım** | **İkisi de** | **Vize arası — görev yok** | — |
| 5 | 21 Kasım Cumartesi | Alp | Misafir rezervasyon/ödeme/iptal API | `feat(api): integrate reservation payment and cancellation` |
| 6 | 23 Kasım Pazartesi | Efe | Check-in/out transaction, hizmet ve temizlik | `feat(stay): implement atomic checkout and housekeeping` |
| 7 | 25 Kasım Çarşamba | Alp | View/procedure raporları, API, Postman | `feat(report): add occupancy revenue and operational views` |
| 8 | 27 Kasım Cuma | Efe | İçerik/görsel, yorum, Gmail ve backend tamamlama | `feat(content): add hotel media reviews and mail outbox` |
| 9 | 28 Kasım Cumartesi | Alp | AI frontend altyapısı ve misafir ekranları | `feat(web): connect public and guest booking screens` |
| 10 | 29 Kasım Pazar | Efe | AI resepsiyon/yönetici ekranları ve grafikler | `feat(web): connect reception administration and charts` |
| 11 | 30 Kasım Pazartesi 09.00–11.30 | Alp | Baştan kurulum, bütünlük/test, ER/3NF/indeks/rapor | `test: verify full installation and document database evidence` |
| 12 | 30 Kasım Pazartesi 14.00–16.30 | Efe | Son iki-makine kontrolü, video ve teslim | `docs: finalize demonstration and delivery package` |

Saatler İstanbul saatidir. 30 Kasım iki oturum arasında Alp'in PR'ı incelenip merge edilir. 1 Aralık yeni özellik günü değildir; hazırlanmış teslimin gönderilmesi içindir.

### Oturum 1 — Alp, 7 Kasım

**Amaç:** “Projeyi açtım ama Java/SQL çalışmıyor” sorununu ilk gün ortaya çıkarmak.

1. GitHub deposunu klonla; `alp-main`i güncel main ile birleştir. Eski kodu henüz yeni özellikmiş gibi kullanma. Bu belgeyi `docs/project-contract.md` yap; ortak adları sabitle.  
2. JDK21 ve Mac MSSQL2022 smoke testini yap. SQL tarafında BEGIN TRAN → geçici test tablosu/trigger → insert → ROLLBACK ile tablo/kayıt geri dönüşünü doğrula. Mevcut proje verisini silme.  
3. Spring Initializr ile Maven/Java21/Boot4.1.2 projesi üret; bölüm11.2 temel dosyaları ve health endpoint'i ekle. Security modülü 13 Kasım'da tamamlanacak; backend port/health şimdiden doğrulansın.  
4. `database/bootstrap.sql`, `scripts/migrate.py`, Mac runbook/ortam şablonu, gitignore, PR şablonu ve CI backend iskeletini oluştur. İlk migration henüz yokken runner “uygulanacak migration yok” diyebilir; hata yutamaz.  
5. `./mvnw test` ve `./mvnw spring-boot:run`; health GET200. DB sürüm çıktısını secret olmadan setup'a ekle.

**Dosyalar:** bölüm11.1 Alp/1 kök dosyaları; bölüm11.2 Alp/1 dosyaları; `database/bootstrap.sql`, `scripts/migrate.py`, `scripts/run-local.sh`, `docs/setup.md`, `docs/project-contract.md`, `docs/handover.md`.

**Kabul:** Repo başka klasöre açılabilir, Maven Wrapper çalışır, DB'ye sorgu atılır, health200. **Efe'ye devir:** Efe'de Java21 ve Database Engine testi; V001 için 13 katalog/takvim tablosu ve ortak veri sözlüğü hazır. PR main'e alındıktan sonra Efe main'i çekerek başlar.

**Öğrenip anlat:** JDK ile IDE farkı, SQL Server ile SSMS farkı, commit ile merge farkı. M4 SQL çalışmıyorsa bu ilk teknik engeldir; sonraki görevlerin çalıştığını varsayma.

### Oturum 2 — Efe, 9 Kasım

1. Alp PR'ını incele; eksik varsa küçük düzeltmeyi Alp yapsın. Main güncellenince `efe-main`e main'i merge et; kendi ortamında aynı health/SQL kontrolünü tekrarla.  
2. V001'i sözlükteki alanlarla oluştur; PK/FK/CHECK/unique ve null kurallarını SQL'de tanımla. SQL dosyasını migration runner'la kendi DB'ne uygula; başarılı version/checksum kaydını kontrol et.  
3. `001_catalog.sql` ile dört otel, her birine üç tip ve 20 oda, fiyatlar, hizmet/yöntem/olanak/personel/takvim ekle. Başlangıç demo temel fiyatları otel başına standart/deluxe/suit sırasıyla: IST 2500/3500/5000, ANK 2000/3000/4500, SIV 1500/2200/3200, CNK 1400/2100/3000 TRY. Bunlar proje verisidir, gerçek piyasa fiyatı değildir.  
4. Bölüm11.3 Efe entity'leri, birleşik HotelAmenityId ve Windows runbook'u yaz. SQL sütunlarını Java alanlarıyla karşılaştır. Jpa validate sorunsuz açılmalı.  
5. Otel başına oda sayısı20, tip3, oda numarası tekrarlarının yalnızca farklı otellerde olduğunu kontrol et. Aynı e-posta ve yanlış FK insert'inin reddini göster.

**Kabul:** 4 otel/12 tip/80 oda; V001 hatasız ve yeniden çağrıda atlanıyor; BCrypt için yapı hazırlanmış, düz parola SQL'de yok. **Alp'e devir:** V001 checksum ve seed komutu; kullanıcı/demo hesapları 13 Kasım auth aşamasında tamamlanacak.

**Öğrenip anlat:** PK/FK/UNIQUE/NULL, int yerine kimlik numarasında neden metin, hotel\_amenities ara tablosu neden var.

### Oturum 3 — Alp, 11 Kasım

1. Main'i alp-main'e al; yerel DB'ne V001 ve katalog seed'i uygula. Başka bilgisayarda SQL'in gerçekten kurulduğunu doğrula.  
2. V002 işlem tablolarını ve Alp entity/id dosyalarını oluştur. İlişki sırası önemlidir: reservations önce, dependent tablolar sonra; payments self-FK ve nullable stay ilişkisini dikkatle kur.  
3. V003 rezervasyon procedure/trigger'larını üret. SQL'i AI'ya topluca bırakma: önce inventory guard, sonra hold+gece fiyatı, sonra ödeme/iptal/expire. Bölüm8 parametre ve transaction sözleşmelerini aynen kullan.  
4. `generate_demo_data.py --phase reservations` ve `002_demo_data.sql` hazırlığını yap. Kimlikler sentetik, rezervasyonlar çakışmasız olsun. Geliştirme testindeki doğrudan SQL için kontrollü yerel fixture kullanıcı oluştur; login API henüz hazır değildir.  
5. `01_schema_and_seed.sql`, `02_reservation_overlap.sql` yaz ve çalıştır. Ayrı SQL penceresinde aynı oda/geceyi aynı anda dene: ikisi birden commit edememeli. Komşu tarih aralıkları kabul edilmeli. Doğrudan INSERT de trigger'dan geçmeli.

**Kabul:** Veritabanında iki kez satılamayan oda; iki gecenin snapshot fiyatı doğru; V001→V003 başka DB'ye kuruluyor. API bu gün tamamlanmış sayılmaz. **Efe'ye devir:** entity'ler ve SQL imzaları sabit; Auth/Catalog katmanı tablo adlarını artık değiştirmeyecek.

**Öğrenip anlat:** `[giriş,çıkış)` aralığı; neden Java'daki if kontrolü yeterli değil; trigger'daki inserted/deleted; iki session yarışı.

### Oturum 4 — Efe, 13 Kasım

1. Main ve V002/V003'ü yerel ortamına al. Auth, security, catalog, staff dosyalarını bölüm11.4'e göre oluştur. Request/response entity değil DTO olsun.  
2. Kayıtta misafir+kullanıcı tek transaction; BCrypt; girişte JWT; `/auth/me`; ADMIN/GUEST/RECEPTION yetki kısıtları. GUEST signup body'deki role/staff alanlarını reddet.  
3. Hotel/roomType/room/season/service/personel CRUD; Room/Season yazması SQL procedure'e gider. Henüz staff operasyon ekranı yok; API Swagger'da sınanır. Yönetici hesabını yalnızca local demo initializer ile oluştur; frontend'de admin kayıt formu yok.  
4. `AuthIntegrationTest.java`, application-test ve test profili; staff görev/rol kuralları. `security.sql` taslağı için hangi CRUD ve EXECUTE haklarının gerektiğini handover'a yaz.  
5. Mac ve Windows'ta register/login, public hotel listesi, admin CRUD, GUEST'in admin isteğinde403 kontrolü. Vize öncesi çalışan SHA'yı handover'a yaz.

**Kabul:** Katalog ve giriş gerçekten SQL'e bağlı, şifre plaintext değil, rol ihlali başarısız. **14–20 Kasım:** kod/review/görev yok. **21 Kasım ilk iş:** Alp bu checkpoint'i kendi makinesinde çalıştırır; bir haftalık aradan sonra önceki hatırlama için 15dk kullanır.

**Öğrenip anlat:** Entity/Repository/Service/Controller rolleri; JWT'nin içeriği şifrelemediği; authentication/authorization farkı. Alp de örnek bir GET'in dört katmanda geçtiği yolu anlatır.

### Oturum 5 — Alp, 21 Kasım

1. Güncel main, kurulum kontrolü ve 15dk tekrar. Ortak ProcedureExecutor, Reservation modülü ve DTO'larını yaz.  
2. Availability endpoint'i fiziksel odaları tip bazında gruplasın. GUEST için bookerGuestId token'dan, personelde body+otel yetkisinden gelsin. Hold, occupants, detay/geçmiş, demo ödeme, iptal ve yöntem endpoint'lerini tamamla.  
3. ExpiryJob'u ekle. Tutar/string para mapping'i, request hash ve idempotency; onay procedure'ü outbox'a yazar fakat gerçek mail job'u henüz yoktur.  
4. `security.sql` uygulama rolünü kur; reservation/payment/stay gibi tablo yazmaları doğrudan kapalı, procedure yetkileri açık olsun. Gerekli katalog CRUD ve SELECT ayrı açık listeyle verilir.  
5. ReservationIntegrationTest ve SQL `03_pricing_expiry_cancel.sql`. Son anda süre bitimi,48saat önce50% iade,23saat önce0%, aynı ödeme tekrarında tek tahsilat, başka misafirin id'sinde404. Test zamanını fixture/Clock ile sabitle; normal API'ye “saati değiştir” parametresi ekleme.

**Kabul:** Postman/Swagger'da kayıt→arama→hold→kişi→demo ödeme→CONFIRMED→iptal/iade. **Efe'ye devir:** CONFIRMED reservationId elde edebiliyor, check-in'e hazır veri var. SQL procedure'lerine ORM save ile alternatif yol açılmamış.

**Öğrenip anlat:** Snapshot fiyat ve idempotency; 30dk zamanını neden frontend belirlemiyor; mail hatasının ödeme transaction'ından ayrılması.

### Oturum 6 — Efe, 23 Kasım

1. V004 ve Stay/Operations modüllerini oluştur. Check-in'de room AVAILABLE ve zaman/ödeme doğrulaması. Eski oda ödemelerini yeni stay'e bağla.  
2. Hizmet ekle/void, hesap procedure'ü, atomik checkout ve temizlik trigger'ları. Resepsiyon housekeeping/personel görev kapsamını tamamla. V005 view'ları gelene kadar operasyon view endpoint'leri henüz devreye girmeyebilir; ilgili eksik handover'da açık olsun.  
3. Split checkout ödeme, bakiye0 durumunda boş parts ve geç çıkış kuralları. Resepsiyon başka oteli yönetemesin.  
4. `security.sql` için yeni EXECUTE hakları, CheckoutIntegrationTest, `04_checkout_rollback.sql`; full seed üretici fazını stay/payment/temizlik için tamamla.  
5. Hata enjekte ederek rollback kanıtı hazırla: yalnızca test DB'de `cleaning_tasks` üzerinde checkout personelinin belirli test kimliğinde THROW yapan geçici test trigger'ı kur. Bu hata checkout'un son yan etkisinde oluşsun. Checkout öncesi ödeme sayısı/bakiye/stay çıkış/rezervasyon/oda/temizlik sayısını kaydet; hatadan sonra hepsi aynı kalmalı. Test sonunda bu yardımcı trigger'ı kaldır. API'de herkese açık fail parametresi açma.

**Kabul:** Başarılı checkout'ta ödeme+COMPLETED+CLEANING+tek temizlik işi; başarısız checkout'ta hiçbiri kısmen kalmıyor. **Alp'e devir:** stay bill alanları sabit ve SQL test kanıtı mevcut.

**Öğrenip anlat:** Transaction'ın sınırı, ROLLBACK, neden kart/banka işlemi gerçekte yapılmıyor, ödeme tablosunda stay\_id neden ilk başta NULL.

### Oturum 7 — Alp, 25 Kasım

1. V005 view/procedure/indeks dosyasını yaz; `Report`/`Audit` modüllerini ekle. Günlük operasyon ve oda durumu endpoint'leri OperationsQueryRepository üzerinden gerçek view okusun. Efe'nin dosyasına yapılacak bu tek ek değişikliği PR açıklamasında belirt; o gün Efe aynı dosyayı düzenlemesin.  
2. Aylık ve dönem raporlarını bölüm10 formülleriyle uygula. Admin filtresi, hotelId yoksa dört otel toplamı; resultset mapping.  
3. Postman koleksiyonuna token ve oluşturulan id'leri test script'iyle environment'a yazan zincir ekle. Geçmişte seed'e yazılmış sabit id'ye bağımlı olmasın.  
4. `05_reports_views.sql`, ReportIntegrationTest. Küçük fixture:2 oda×2 gece=4 kapasite,1 dolu oda-gece=%25; iki ödeme+bir hizmette join çarpılması olmadığını göster.  
5. ER/3NF ve final report iskeletini başlat; benchmark SQL taslağını oluştur. Ölçümleri henüz yapılmadıysa “bekliyor” yaz.

**Kabul:** API'den procedure/view çağrısı gösterilebiliyor; raporun beklenen sayısı elle doğrulanmış. **Efe'ye devir:** Frontend grafik alanları ve bütün P0 backend akışı sabit. P0 bozuksa sonraki oturumda önce hata giderilir; ekler sessizce tamamlandı sayılmaz.

**Öğrenip anlat:** View vs procedure, nakit tahsilat vs konaklama geliri, COUNT/SUM join çarpılması, doluluk paydası.

### Oturum 8 — Efe, 27 Kasım

1. Content/Review/Mail dosyaları; dosya tipi/boyut/path doğrulaması, otel görseli/kapak ve olanak güncelleme, public yorum listesi ve tek yorum kuralı.  
2. EmailOutboxJob ve MailService; MAIL\_ENABLED=false ile seed/testte gönderim kapalı. Uygun Gmail uygulama şifresi ortamda tanımlanınca yalnızca izin verilen kendi test adresine bir gerçek onay e-postası gönder; outbox SENT doğrula. SMTP'yi yanlış ayarla; rezervasyonun yine CONFIRMED kaldığını ve retry kaydını doğrula.  
3. `ContentIntegrationTest`, `06_permissions.sql`; başka kullanıcı yorumu, yanlış dosya türü, duplicate yorum, misafirin upload isteği başarısız olsun.  
4. Auth/Catalog/Reservation/Stay/Reports API listesini frontend sözleşmesine göre son kez karşılaştır. `/v3/api-docs` çıktısını incele; swagger ile elle birkaç örnek. Security varsayılanının açık kalmadığını doğrula.  
5. Frontend AI girdisi için endpoint/örnek hata/enum'ları contract'ta sabitle. Yeni kolon/sınıf gerekiyorsa V006 düzeltmesiyle, tüm katmanların birlikte güncellenmesiyle yapılır.

**Kabul:** Backend sözleşmesi donar; gerçek mail testi sonucu ve eksikler kayıtlı. **Alp'e devir:** 28 Kasım'da AI, tasarımını bilinen API'ye göre yapacak; var olmayan endpoint uydurmayacak.

**Öğrenip anlat:** Dosya yükleme metadata'sı vs gerçek dosya, outbox ve transaction sonrası gönderim, yorumun konaklama sahipliği.

### Oturum 9 — Alp, 28 Kasım

1. Frontend'i React/TS/Vite ile kur; root/ortak bileşenler, types ve istemci. Bölüm11.5 Alp dosyalarını AI'ya küçük gruplarla üret; önce login \+ hotel listesiyle gerçek API bağlantısını doğrula.  
2. Misafir akışı: otel/tarih arama→hold→tüm kişilerin bilgileri→30dk sayaç→demo split ödeme→onay→rezervasyonlarım→iptal/iade→geçmiş yorum. Backend'den dönmeyen fiyatı frontend icat etmesin.  
3. Olanak/iletişim/galeri; boş/yükleniyor/hata/expired durumları ve mobil görünüm. serverTime farkına göre sayaç; backend her ödeme anında tekrar yetkili karar verir.  
4. `npm ci`, `npm run build`; tarayıcıda gerçek SQL'e yeni rezervasyon yazıldığını kontrol et. Başka user'la eski detay URL'sine girmeyi dene; backend404 olmalı.  
5. Ortak css/types/router dosyalarının sahipliğini handover'a yaz. 29 Kasım AppRoutes'u Efe tamamlayacak; Alp aynı anda değiştirmeyecek.

**Kabul:** Misafir ekranları gerçek API ile çalışıyor; sadece maket değil. **Efe'ye devir:** frontend lock dosyası, component prop'ları, route taslağı ve örnek demo hesap.

**Öğrenip anlat:** JSON alanlarının SQL sütunlarıyla eşleşmesi, browser network panelinde request/response, istemci rol gizlemenin tek başına yetki olmaması.

### Oturum 10 — Efe, 29 Kasım

1. Frontend main'i al, `npm ci`; dependency sürümü değiştirmeden staff API ve sayfaları ekle. Dashboard doğrudan günlük view endpoint'ini kullansın.  
2. Resepsiyon: misafir adına rezervasyon, check-in, hizmet/void, canlı hesap, ödeme parçalarıyla checkout, oda/temizlik/personel. ADMIN: zorunlu katalog CRUD, personel hesabı, hotel content, yorum görünürlüğü, audit.  
3. CrudPanel/CatalogForms ortak kalıbını kullan; version/409 hatası kullanıcıya form yenileme mesajı versin. Her formun zorunlu alanı contract ile aynı.  
4. Report sayfasında hotel/tarih filtresi, doluluk ve net tahsilat grafiği, hizmet/oda tipi tablo-grafikleri. Hesaplamayı browser'da yeniden yapma; para string'ini yalnızca grafikte görüntüleme için güvenli number'a çevir.  
5. AppRoutes ve CI frontend adımı. `npm run build`; üç rolü ayrı oturumla dene; ADMIN olmayan birinin rapor endpoint'inde403. Bir gerçek check-in/out ve temizlik→AVAILABLE döngüsünü tarayıcıda tamamla.

**Kabul:** Dersin üç rol ekranı gerçek API ile bütünleşmiş. **Alp'e devir:** Backend/frontend kaynakları feature freeze; 30 Kasım yeni özellik yok, yalnızca hata düzeltme ve kanıt.

**Öğrenip anlat:** Katalog formu→DTO→service→DB yolu; resepsiyonun yalnızca kendi otelini görmesi; grafik etiketlerinin rapor formülleri.

### Oturum 11 — Alp, 30 Kasım sabah

1. Yeni boş `AnadoluHotelsTest` üzerinde bootstrap→tüm migration→full seed→uygulama/test. Günlük development DB'yi düşürme. `01_schema_and_seed.sql` otel başına20/50/200 ve tüm ilişkileri doğrulasın.  
2. Maven unit+sql-it ve frontend build; Postman akışı; çakışma, süre sonu, aynı ödeme tekrarı, başka otel erişimi, rollback, sezon geçişi, yorum ve mail durumları. Başarısız olanı düzelt; gerçekten çalışmayan testi pass yazma.  
3. Ayrı benchmark DB'de indeks öncesi/sonrası gerçek ölçüm; sonuçları docs/index-benchmark.md'ye yaz.  
4. Tam ER diyagramı ve normalization; final-report'ta kaynaklar, ekranlar, SQL nesneleri ve gerçek test sonuçları. Katkı tablosunu commit'lere göre doldur.  
5. PR merge; Efe'nin öğleden sonraki kontrolü için son commit SHA, kurulum komutları ve kalan sınırlamaları handover'a yaz.

**Kabul:** Sıfırdan kurulabilen teslim adayı; sahte ölçüm/kanıt yok. **Efe'ye devir:** Öğleden sonra Efe kendi makinesinde aynı SHA'yı kurar; günlük DB'deki rastgele veriye bağımlı sunum yapılmaz.

### Oturum 12 — Efe, 30 Kasım öğleden sonra

1. Alp'in main'ini al; kendi Windows ortamında temiz kurulum ve frontend/backend build. Sonuç farkı varsa yalnızca düzeltme PR'ı. İki işletim sistemindeki test farkını rapora yaz.  
2. docs/demo-script.md sırasıyla kısa video kaydet. İkiniz de en az bir SQL nesnesini, bir backend katman zincirini ve bir hata senaryosunu açıklayın. Videoda gerçek secret/kimlik gösterilmesin.  
3. Yönergenin istediği YouTube yüklemesini ekip yapar; öğretmenin erişebileceği görünürlük seçilir ve link rapora eklenir. Bu planın hazırlanması video yüklemesinin yapıldığı anlamına gelmez.  
4. Postman/export, rapor, ER, SQL ve README kurulumunu son kontrol et; teslim checklist'ini gerçek durumla işaretle. Gerekirse öğretmenin istediği formatta raporu ayrıca dışa aktar.  
5. Son PR'ı Alp inceler; main'e merge. Teslim edilen main SHA'sını rapora yaz. 1 Aralık'ta bu teslim gönderilir; günlük dev ortamından farklı son dakika kodu eklenmez.

**Kabul:** Repository, SQL/seed, frontend/backend, rapor/ER/benchmark, test koleksiyonu ve erişilebilir video linki birbirini tutuyor.

## 13\. Git akışı — her çalışma gününde uygulanacak komutlar

### İlk klonlama

```sh
git clone https://github.com/arslan468/Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi.git
cd Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi
git fetch origin
git switch alp-main
git merge origin/main
```

Efe `git switch efe-main` kullanır. Var olan üç branch korunur; ek feature branch zorunlu değildir. Kişisel branch'iniz kendi yerel değişiklikleriniz içindir, main doğrulanmış ortak kaynaktır. Uzun yaşayan kişisel branch'ler nedeniyle PR'da **Create a merge commit** tercih edin; sürekli squash/rebase kullanıp eski commit'lerin tekrar görünmesini zorlaştırmayın.

### Her oturumun başı

```sh
git status
git fetch origin
git switch alp-main
git pull --ff-only origin alp-main
git merge origin/main
```

Efe iki yerde `efe-main` yazar. Yerelde kaydedilmemiş çalışma varsa önce ne olduğunu inceleyin; körlemesine reset/clean yapmayın. `origin/main`i birleştirdikten sonra yeni migration varsa yerel DB'ye uygulayın. Frontend lock değiştiyse `npm ci`. Önceki kişinin kontrolünü kendi makinenizde bir kez çalıştırın.

### Gün sonunda

```sh
git diff
git status
git add <yalnizca-bu-gorevin-dosyalari>
git commit -m "takvimdeki uygun commit mesaji"
git push origin alp-main
```

Komuttaki `<...>` açıklama yer tutucusudur; olduğu gibi yazılmaz. `git add .` öncesinde secrets/runtime dosyası olmadığını görmek yerine ilgili dosyaları açıkça stage etmek daha anlaşılırdır. Çok büyük işi mantıklı ara commit'lere bölebilirsiniz; günün sonunda eksik işi tamamlandı diye tanımlamayın.

GitHub'da base=`main`, compare=`alp-main` (Efe için `efe-main`) PR açılır. Açıklamada: ne değişti, migration numarası/komutu, hangi test gerçekten geçti, diğer kişinin ne yapacağı. Diğer kişi diff'i okur; en az bir kritik API/SQL kontrolünü doğrular; uygunsa merge eder. Çalışmayan PR merge edilmez. Main'e doğrudan push yapılmaz.

Merge sonrasında sıradaki kişi:

```sh
git fetch origin
git switch efe-main
git merge origin/main
git push origin efe-main
```

Sonra **yerel migration çalıştırılır**; `git pull` bunu otomatik yapmaz. SQL Server data/backup dosyasını bir branch'ten diğerine kopyalayarak çalışma yapılmaz. Çakışma çıkarsa iki sürümün iş kuralını okuyup birlikte çözün; bütün dosyaya rastgele “accept ours/theirs” uygulanmaz. `force push`, `reset --hard`, geçmişi silme bu rutin akışın parçası değildir.

### Ortak dosya değişikliği

`pom.xml`, `application.yml`, `api/types.ts`, `AppRoutes.tsx`, `security.sql`, migration numaraları ve project-contract paylaşılan sözleşmelerdir. Gündeki sahibi takvimde bellidir. Değişiklik gerektiren diğer kişi handover'a yazar; aynı dosyada paralel çalışma yapılmaz. Örneğin Alp 28 Kasım'da AppRoutes iskeletini merge eder; Efe 29 Kasım'da o sürümden devam ederek staff sayfalarını bağlar.

## 14\. Yeni başlayanlar için uygulama yöntemi

Bir özelliği geliştirirken tek bir dikey akışı bitirin. Örneğin oda arama:

1. SQL procedure'ünü doğrudan çalıştır, bir oda/tarih için beklenen sonucu elle doğrula.  
2. Repository'den aynı procedure'ü çağır; SQL/Java tarih ve para tiplerini kontrol et.  
3. Service'te yetki/parametre iş kurallarını uygula.  
4. Controller'da DTO validation ve HTTP yanıtını ekle.  
5. Postman'da olumlu ve bir olumsuz örnek dene.  
6. Frontend o endpoint'i çağırsın; browser network panelindeki JSON'u sözleşmeyle karşılaştır.  
7. Sonucu DB'den doğrula, sonra commit.

`Repository` veri kaynağına erişir; `Service` iş akışını yürütür; `Controller` HTTP'yi karşılar; `Entity` tabloyu temsil eder; `DTO` dışarıya izin verilen alanları taşır. `Trigger` tablo değişikliğinde SQL Server'ın çalıştırdığı kuraldır. `Stored procedure` parametreli veritabanı işlemidir. `View` kayıt tutmayan sorgu görünümüdür. `Transaction` birlikte başarı/başarısızlık gereken adımları atomik yapar. Bunları yalnızca tanım olarak ezberlemeyin; kendi projenizdeki örneği anlatın.

AI'ya her seferinde yalnızca bir modülün sözleşmesini verin. Üretilen SQL'i çalıştırmadan, Java'yı build etmeden veya ekranı gerçek API ile denemeden kabul etmeyin. Hata gelince tüm projeyi yeniden ürettirmeyin; hata mesajı, ilgili dosya ve beklenen davranışı verip küçük düzeltme isteyin.

### Frontend üretimi için kullanılacak ana talimat

> Bu depoda frontend geliştir. Önce docs/project-contract.md dosyasını ve backend OpenAPI çıktısını oku. React, TypeScript ve Vite kullan; arayüz Türkçe, kod İngilizce olsun. Backend Spring Boot, veritabanı MSSQL'dir. Endpoint, DTO alanı veya enum uydurma. Para değerleri string gelir; yalnızca görüntülemede biçimlendir. Önce sana atanmış sayfa grubunu ve ortak api/client.ts üzerinden gerçek bağlantıyı tamamla. Backend dosyalarını ve SQL sözleşmesini kendiliğinden değiştirme. Mock başarı veya localStorage'da sahte rezervasyon oluşturma. Ödeme demo etiketli olsun; kart bilgisi toplama. Loading/error/empty/expired/401/403/409 durumlarını göster. Kullanıcıya teknik implementation ayrıntıları gösterme. npm run build çalıştır ve hangi akışın gerçek backend ile doğrulandığını bildir. Atanmamış dosyada değişiklik gerekiyorsa önce somut gerekçesini belirt.

Bu talimata günün dosya listesini ekleyin. Önce guest grubu (Alp), ardından staff/admin grubu (Efe). Arayüzün menüyü gizlemesi backend yetkilendirmesinin yerine geçmez.

## 15\. Kabul senaryoları ve kanıt listesi

| No | Senaryo | Beklenen sonuç | Kanıt |
| :---- | :---- | :---- | :---- |
| T01 | Boş DB'ye sıralı kurulum | 27 tablo, nesneler ve seed; her otelde20/50/200 | migrate log \+ sayım SQL |
| T02 | Migration ikinci kez | Checksum aynıysa atlar; veri çoğalmaz | runner sonucu |
| T03 | Aynı odada kesişen tarih | SQL trigger/unique tahsis ikinciyi engeller | doğrudan SQL ve API409 |
| T04 | İki session son odaya aynı anda | En fazla bir COMMIT; diğerinde hata/409 | iki SQL penceresi/video |
| T05 | Önceki çıkış \= sonraki giriş | İki rezervasyon kabul | SQL gece satırları |
| T06 | Sezon sınırını aşan3gece | Her gece doğru tarifede; toplam eşit | nights sorgusu \+ API |
| T07 | Onaydan sonra katalog fiyatı değişikliği | Eski nights/tutar değişmez | önce/sonra karşılaştırma |
| T08 | 30dk dolduğu anda ödeme | 410; ödeme/onay yok; yeni aramada oda uygun | sabit saat fixture |
| T09 | Ödeme butonuna iki kez | Tek operation ve tahsilat; aynı sonuç | payments sayımı |
| T10 | Ödeme toplamı eksik/fazla | 400; CONFIRMED yok, ödeme yok | API \+ SQL |
| T11 | Girişe tam24saat /23:59:59 | İlki50%, ikincisi0% iade | zaman fixture \+ refunds |
| T12 | İptal isteğinin tekrarı | İkinci iade yok | cancellation operation unique |
| T13 | Oda temiz değilken check-in | 409; stay oluşmaz | API \+ SQL |
| T14 | Check-in / başarılı check-out | OCCUPIED / CLEANING, tek temizlik işi | trigger sonucu/video |
| T15 | Checkout son adımında hata | Ödeme, çıkış, durum, temizlik tamamen eski halde | önce/sonra SQL \+ video |
| T16 | Ek hizmet×adet \+ split ödeme | Doğru bakiye, ikinci oda ödemesi yok | bill \+ payments |
| T17 | Geç çıkış tekrar isteği | Son gece×2 yalnızca bir satır; çakışıyorsa ret | adjustment unique \+ API |
| T18 | Erken çıkış | İade yok; gerçekleşmeyen geceler doluluk sayılmaz | bill \+ rapor |
| T19 | Başka misafir/otel id'sine erişim | 404/403; veri sızmaz | iki hesap Postman |
| T20 | Resepsiyonun fiyat/ADMIN yetkisi denemesi | 403; DB değişmez | API \+ SQL |
| T21 | Günlük event/oda durumu | Gerçek view'dan, temizliği olmayan oda da listede | SQL view \+ API |
| T22 | 2oda×2gece fixture | Kapasite4, dolu1, doluluk25%; join tutarı katlanmaz | SQL \+ ReportIntegration |
| T23 | Yorum: başkasının/tamamlanmamış/ikinci | Ret; izin verilen tamamlanmış için1 yorum | API |
| T24 | Geçersiz upload/path girişimi | 400; dosya/metadata oluşmaz | ContentIntegration |
| T25 | Gmail doğru / SMTP hatalı | SENT / FAILED-retry; rezervasyon iki durumda da CONFIRMED | outbox \+ test posta |
| T26 | Temizlik bitişi | DONE \+ completed\_at \+ oda AVAILABLE | SQL \+ tarayıcı |
| T27 | Uygulama hesabıyla direkt reservation DML | Yetki reddi; izinli procedure çalışır | ayrı DB login sorgusu |
| T28 | İndeks performansı | Gerçek IO/CPU/elapsed önce-sonra, ham sonuç | benchmark raporu |

Tam30dk ve24saat sınırlarını gerçek zaman bekleyerek sınamak yerine test fixture/sabit saat kullanın. Eşzamanlılık testi iki ayrı DB bağlantısı gerektirir; aynı bağlantıda sırayla iki INSERT yarış testi değildir. Rollback testi ilk adım validation hatasıyla sınırlı kalmamalı; bazı yazmalar yapıldıktan sonraki hata da gösterilmeli.

## 16\. Sunum ve rapor planı

Önerilen kısa video akışı (yaklaşık8–10dk; hocanın süre şartı varsa ona uyarlanır):

1. Dört otel, sistem amacı, roller ve ER özeti.  
2. Üye giriş, tarih/oda tipi arama, gecelik fiyat ve demo ödeme sonrası otomatik onay.  
3. Aynı odaya çakışma denemesi; SQL nesnesinin hatayı ürettiğini gösterme.  
4. Resepsiyon check-in, ek hizmet, split ödeme, checkout; oda durumunun trigger ile değişmesi.  
5. Son aşamada kasıtlı checkout hatası; önce/sonra SQL sorgularıyla ROLLBACK.  
6. Temizlik tamamlama, yönetici fiyat/personel işlemi, view/procedure raporu ve grafik.  
7. Örnek veri sayıları, normalizasyon ve indeks karşılaştırması; test/katkı/kısıtlar.

Alp ve Efe sunumdan önce birbirine şu soruları cevaplasın: “Bu oda iki istekle neden çift satılmıyor?”, “Gece fiyatı nasıl sabitleniyor?”, “Ön ödeme hangi ilişkiyle tutuluyor?”, “Checkout hatasında hangi tablolar geri dönüyor?”, “Resepsiyon başka oteli neden göremiyor?”, “Bu grafik hangi procedure'den geliyor?”, “Kod çekmek DB'yi neden güncellemiyor?” Cevapta ilgili dosyayı ve SQL nesnesini açın.

Final raporunda: gereksinim matrisi, ER ve3NF, veri sözlüğü, trigger/procedure/view kısa açıklamaları, transaction kanıtı, API/rol matrisi, test sonuçları, gerçek indeks ölçümleri, arayüz örnekleri, Git katkıları, kurulum ve video linki bulunmalı. Kişisel yerel testlerin gerçekten koştuğu ortamı yazın. Kodun AI ile üretilen kısımlarını ders politikasına uygun biçimde belirtin; ikiniz de mantığını açıklayın.

## 17\. Teslim kontrolü ve kapsam riski

- [ ] Main'den yeni klasöre alınca Java/MSSQL/frontend kurulumu README ile çalışıyor.  
- [ ] Migration ve full seed temiz test DB'de çalıştı;80/200/800 toplamı ve otel bazlı alt sınırlar doğrulandı.  
- [ ] Çakışma Java dışında SQL'de de engellendi; iki bağlantı testi yapıldı.  
- [ ] En az3 trigger (bu planda8),3 procedure (bu planda18),2 view (bu planda3) ve gerçek API kullanımı gösterildi.  
- [ ] Checkout tek transaction; son adım hatasında rollback kanıtı var.  
- [ ] JWT ve üç rol; sahiplik/otel kısıtları, şifre hash, secret gitignore kontrol edildi.  
- [ ] Misafir/resepsiyon/yönetici temel ekranları gerçek API'ye bağlı.  
- [ ] İptal/iade/expiry/idempotency ve fiyat snapshot kuralları sınandı.  
- [ ] Seçilen ek özelliklerin her biri tamamlandı veya açık eksik olarak işaretlendi.  
- [ ] Postman koleksiyonu, ER/3NF, rapor, gerçek indeks karşılaştırması ve video linki hazır.  
- [ ] Her iki kişi her katmandan örnek açıklayabiliyor; final main SHA raporda.

**Checkpoint'ler:** 13 Kasım'da SQL/JWT/katalog çalışmıyorsa 21 Kasım'da önce bunu toparlayın. 25 Kasım'da rezervasyon ve checkout çekirdeği bozuksa 27 Kasım oturumunun ilk işi hatayı düzeltmektir. 29 Kasım'da çalışan çekirdek ekranlar önceliklidir. Ek özellik yetişmezse bunu raporlayın; tamamlanmayan özellik için sahte veri/başarı ekranı eklemeyin. Süreyi aşmadan tüm kapsamın tamamlanacağına dair garanti yoktur; AI çıktısının kalitesi ve ilk kurulum sorunları belirleyicidir.

Bu plan kapsamında ayrıca canlıya alma yoktur. Gerçek ödeme altyapısı, üretim güvenlik sertifikasyonu, gerçek kimlik verisi ve gerçek otel işletmesiyle entegrasyon teslim iddiası değildir. Yerelde çalışan, sınırları açık bir ders prototipi hedeflenir.

## 18\. Teknik kaynaklar ve yönerge eşlemesi

Proje kaynağı: ekipçe sağlanan `Veritabani_Projesi_Otel_2026-2027.pdf`. Yönergedeki OdaTipi→room\_types, Oda→rooms, SezonFiyati→season\_prices, Misafir→guests, Kullanici→users, Personel→staff, Rezervasyon→reservations, Konaklama→stays, EkHizmet→extra\_services, KonaklamaHizmeti→stay\_services, Odeme→payments (+payment\_operations), TemizlikKaydi→cleaning\_tasks, IslemLog→audit\_logs eşlemesi rapora da eklenir.

Teknik kararları doğrulamak ve kurulum hatalarında başvurmak için resmi kaynaklar:

- [Spring Boot sistem gereksinimleri](https://docs.spring.io/spring-boot/system-requirements.html) — Boot/Java/Maven uyumu.  
- [Spring Boot proje sayfası](https://spring.io/projects/spring-boot/) — stabil sürüm bilgisi.  
- [springdoc-openapi](https://springdoc.org/) ve [uyumluluk FAQ](https://springdoc.org/faq.html) — Swagger/OpenAPI bağımlılığı.  
- [SQL Server container desteği](https://learn.microsoft.com/en-us/sql/linux/containers/deploy?view=sql-server-ver16) — ARM/emülasyon sınırı ve istemci bağlantısı.  
- [sp\_getapplock](https://learn.microsoft.com/en-us/sql/relational-databases/system-stored-procedures/sp-getapplock-transact-sql?view=sql-server-ver16) — transaction sahipli kilit ve dönüş kodları.  
- [SQL TRY/CATCH](https://learn.microsoft.com/en-us/sql/t-sql/language-elements/try-catch-transact-sql?view=sql-server-ver16) — transaction hata yönetimi.  
- [STATISTICS IO](https://learn.microsoft.com/en-us/sql/t-sql/statements/set-statistics-io-transact-sql?view=sql-server-ver16) ve [STATISTICS TIME](https://learn.microsoft.com/en-us/sql/t-sql/statements/set-statistics-time-transact-sql?view=sql-server-ver16) — performans ölçümü.  
- [Gmail uygulama şifreleri](https://support.google.com/mail/answer/185833?hl=tr) — iki adımlı doğrulama ve hesap uygunluğu.  
- [Vite başlangıç](https://vite.dev/guide/) — frontend kurulumu ve Node gereksinimleri.  
- [GitHub depo](https://github.com/arslan468/Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi) — mevcut main/alp-main/efe-main düzeni.

**Uygulama durumu:** Bu belge tasarım ve yol haritasıdır. SQL migration'ları, Java/React dosyaları ve testler henüz bu çalışma kapsamında geliştirilip çalıştırılmamıştır. Günlük görev tamamlandığında sözleşmedeki davranış gerçek sonuçla doğrulanacaktır.