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
