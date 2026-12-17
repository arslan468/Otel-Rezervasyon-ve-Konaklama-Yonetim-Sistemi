# Sürüm notları

Bu dosya teslim edilen sürümün kısa özetidir. Ayrıntılı günlük değişiklikler `docs/handover.md`,
gerekçeli kararlar `docs/decisions.md` içindedir. Sürüm etiketi (`v1.0`) GitHub'da bu notla
eşleşir: etiketin gösterdiği commit, değerlendirmeye sunulan kodun tam hâlidir.

## v1.0 — teslim sürümü (Aralık 2026)

### Veritabanı (SQL Server 2022)
- 24 tablo, 3NF; ödevin 13 tablosunun hepsi ve çoklu otel, çakışma kilidi, takvim, e-posta kuyruğu gibi ek tablolar.
- 8 trigger: çakışan rezervasyon engeli (`tr_reservations_inventory`), check-in/check-out ve temizlikte oda
  durumu (`tr_stays_room_status`, `tr_cleaning_tasks_room_status`), işlem geçmişi (`tr_reservations_audit`,
  `tr_payments_audit`) ve doğrulama trigger'ları.
- 13 stored procedure (boş oda arama, konaklama toplamı, aylık rapor, rezervasyon, ödeme, iptal, check-in,
  check-out ...), 8 fonksiyon, 4 view, 14 ek indeks.
- Check-out tek transaction'da; hata olursa tamamı ROLLBACK.
- Örnek veri: 4 otel, 80 oda, 200 misafir, 800 rezervasyon. Tek dosyalık kurulum betiği:
  `database/anadolu_hotels_tam_kurulum.sql`.

### Backend (Spring Boot 4.1, Java 21)
- Katmanlar: Controller, Service, Repository, Entity (JPA, salt okunur, açılışta şema doğrulaması), DTO.
- REST: GET/POST/PUT/DELETE. JWT (HS256, 60 dk) ve üç rol: misafir, resepsiyon, yönetici.
- Procedure ve view'lar API'den çağrılır; veritabanı hata kodları anlamlı HTTP durumlarına çevrilir.
- Zamanlanmış işler: süresi dolan blokajları kapatma, onay e-postası gönderme (outbox).

### Frontend (React 19, TypeScript, Vite)
- Misafir: kayıt/giriş, boş oda arama, rezervasyon, ödeme, iptal, geçmiş konaklamalar.
- Resepsiyon: bugünün giriş/çıkışları, check-in, ek hizmet, hesap, check-out, oda panosu, temizlik.
- Yönetici: otel, oda tipi, sezon fiyatı, oda, ek hizmet ve personel ekle/düzenle/sil; raporlar ve grafikler;
  işlem geçmişi.

### Test ve otomasyon
- Her PR'da beş CI işi: backend testleri (119), gerçek SQL Server'da 14 SQL test dosyası ve indeks ölçümü,
  Docker imajı, frontend derlemesi, gerçek backend'e karşı Postman/newman (41 istek).
- `main`'e birleşen kod, açıldığında Mac'teki self-hosted runner ile otomatik yayınlanır.

### Kurulum
- Geliştirme: `docs/setup.md`. Canlı ortam: `docs/deploy.md`.
- Gizli değerler (JWT anahtarı, veritabanı ve demo parolaları, e-posta uygulama şifresi) depoda yoktur;
  yalnız `.env` dosyasında tutulur.

### Bilinen sınırlar
- Ödemeler demo amaçlıdır; gerçek tahsilat yapılmaz.
- Bir rezervasyon tek oda içindir.
- Frontend için otomatik bileşen testi yoktur (tip denetimi ve uçtan uca API testleri var).
