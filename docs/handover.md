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
