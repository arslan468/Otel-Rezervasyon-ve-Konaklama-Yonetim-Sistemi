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
