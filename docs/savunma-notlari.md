# Savunma notları: hocanın soruları (issue #23)

Bu not, Hakan Aydın'ın 14 Aralık'ta açtığı issue #23'teki uyarı, eksik ve sorulara
verilecek cevapları ve kanıtların yerini toplar. Sunumda bu sırayla anlatılabilir.

## 1. SA parolası uyarısı

**Durum: düzeltildi.** Kökteki `docker-compose.yml` SA parolasını yalnızca `.env`'den okur:

```yaml
MSSQL_SA_PASSWORD: ${MSSQL_SA_PASSWORD:?MSSQL_SA_PASSWORD .env dosyasında tanımlı olmalı}
```

`:?` biçimi değişken yoksa compose'u hata mesajıyla durdurur. Varsayılan parola yoktur.

16. günde iki yer daha temizlendi:

- `archive/eski-calismalar/backend/docker-compose.yml` (eski Flask denemesinden kalma arşiv) hâlâ
  `${MSSQL_SA_PASSWORD:-...}` ile varsayılan parola içeriyordu. Aynı `:?` biçimine çevrildi ve
  kurulum dokümanındaki parola silindi. O parola git geçmişinde durduğu için "yanmış" sayılır.
  Yeni sistemin hiçbir yerinde kullanılmaz.
- CI'daki geçici SQL Server için yazılı sabit parola kaldırıldı. Artık `CI_MSSQL_SA_PASSWORD`
  secret'ı ya da her çalıştırmaya özel üretilen bir değer kullanılır.

Gerçek sırların (DB, JWT, demo parolası, Gmail uygulama şifresi) tamamı yalnızca Alp'in
Mac'indeki `.env` dosyasındadır. `.env` depoya girmez (`.gitignore`), örneği `.env.example`'da boş
alanlarla durur.

## 2. Eksikler

| Eksik | Durum |
| --- | --- |
| Yönetici ekranlarının frontend'i | **Tamam (15. gün, PR #24).** `/admin`: rapor grafikleri, katalog (otel, oda tipi, sezon fiyatı, oda, ek hizmet), personel ve hesap açma, işlem geçmişi |
| Rapor | 17. gün yazılıyor (`docs: final rapor`). Bu not, `docs/test-report.md` ve `docs/index-benchmark.md` raporun bölümlerine kaynak olacak |
| Video | 17. gün senaryo, 18. gün çekim ve link (`docs: video ve canlı site linki, v1.0`) |

## 3. Soru: No-show ve süre dolumunu ne tetikliyor?

İkisi bilerek farklı tasarlandı.

### Süre dolumu (PENDING -> EXPIRED): zamanlayıcı + istek anında kontrol

| Katman | Ne yapar | Nerede |
| --- | --- | --- |
| Zamanlayıcı | Dakikada bir `usp_expire_reservations` çağrılır. 30 dakikası dolmuş PENDING rezervasyonlar tek UPDATE ile EXPIRED olur. Trigger oda/gece kilitlerini siler | `job/ReservationExpiryJob` (`@Scheduled(fixedDelay = 60_000)`), V006, V003 `tr_reservations_inventory` |
| İstek anında | Ödeme gelince süre yeniden kontrol edilir. İş henüz çalışmamış olsa bile süresi geçmiş blokaj ödenemez: 51002 -> HTTP 410 `HOLD_EXPIRED` | V006 `usp_pay_reservation` |
| Aramada | Müsaitlik araması süresi geçmiş PENDING'i zaten boş sayar | V005 `usp_find_available_rooms` |

**Neden ikisi birden?** Zamanlayıcı en fazla 1 dakika gecikir. Doğruluk istek anındaki kontrolle,
düzen (ekranda doğru durum, kilitlerin birikmemesi) zamanlayıcıyla sağlanır. Yalnız zamanlayıcı
olsaydı, 30. dakika ile işin çalıştığı an arasında süresi geçmiş blokaj ödenebilirdi. Yalnız
istek anında kontrol olsaydı, kimse dokunmayan rezervasyonlar sonsuza kadar PENDING görünürdü.

İş `fixedDelay` kullanır: önceki çalışma bitmeden yenisi başlamaz. Hata olursa loglanır ve bir
sonraki dakika yeniden dener. Audit'te kaynak `JOB`, kullanıcı boş görünür.

### No-show (CONFIRMED -> NO_SHOW): personel kararı, zamanlayıcı yok

- Resepsiyon `POST /reception/reservations/{id}/no-show` ile gerekçe yazarak yapar
  (`usp_mark_no_show`, V006).
- Kural: giriş gününün **ertesi günü 14.00'ten** (İstanbul) sonra yapılabilir. Daha erken denenirse
  51003 -> 409.
- İade yoktur. Oda kilitleri trigger ile kalkar.

**Neden otomatik değil?** Misafir gece geç gelebilir, otelin arayıp haber almış olması mümkündür.
Ödemesi alınmış bir rezervasyonu sistemin kendiliğinden iptal etmesi iş açısından riskli, geri
alınması zor bir karardır. Bu yüzden karar insana bırakıldı, sistem yalnızca zaman kuralını
zorunlu kılar. Ödenmemiş blokaj için böyle bir risk yoktur, o yüzden onu sistem kapatır.

**Kanıtlar:** `database/tests/07_payment_cancel_expire.sql` (süre dolumu, erken no-show 51003,
misafirin no-show yapamaması 51007), `ReservationExpiryJobTest`.

## 4. Soru: Postman'da 409, ROLLBACK ve 401/403 senaryoları var mı?

**Evet.** `postman/` klasöründe. Ayrıca CI'daki `api` işi koleksiyonu her PR'da gerçek SQL
Server ve gerçek backend'e karşı newman ile koşar. Bir beklenti tutmazsa PR kırmızı olur.

| Senaryo | Postman isteği | Beklenen | Mekanizma |
| --- | --- | --- | --- |
| Çakışan rezervasyon | 03 / "Odalar dolana kadar blokaj -> 409" | 409 `ROOM_UNAVAILABLE` | `room_night_locks` PK (oda, gece) + `UPDLOCK, HOLDLOCK` (V003, V005) |
| Ödeme ROLLBACK | 03 / "Ödeme YANLIŞ tutar" + "Kanıt: hâlâ PENDING" | 400 `PAYMENT_AMOUNT_MISMATCH`, durum değişmez | `usp_pay_reservation`: `XACT_ABORT ON` + TRY/CATCH + ROLLBACK |
| Tekrar ödeme | 03 / "Aynı ödeme tekrar" | Aynı işlem no, tek tahsilat | `UNIQUE(reservation_id, operation_type)` |
| Check-out ROLLBACK | 04 / "Check-out YANLIŞ tutar" + Kanıt 1–4 | 400; konaklama açık, rezervasyon CHECKED_IN, hesap aynı, oda OCCUPIED | `usp_check_out` tek transaction (V008) |
| Token yok | 02 / "Token yok -> 401" | 401 `UNAUTHENTICATED` | `SecurityConfig`, `RestSecurityHandlers` |
| Yanlış rol | 02 / misafir -> admin, misafir -> resepsiyon, resepsiyon -> personel | 403 `FORBIDDEN` | `SecurityConfig` URL-rol kuralları |

Veritabanı tarafındaki ROLLBACK kanıtı: `database/tests/10_check_out_and_rollback.sql`. Bu test
check-out'un son adımında bilerek hata ürettirir ve önce/sonra verisinin aynı olduğunu CI
günlüğüne yazar ("10 rollback kanıtı: önce [...] sonra [...]").

## 5. Soru: JWT kurcalama canlı gösterilebilir mi?

**Evet, üç şekilde.** Hepsi `02 Yetki` klasöründedir:

1. **İmza değişti:** imzanın ilk karakteri değiştirilir -> 401.
2. **Rol ADMIN yapıldı:** token'ın gövdesi çözülür, `"role":"GUEST"` -> `"ADMIN"` yazılır, imza
   aynı bırakılır, `/admin/reports/monthly` istenir -> 401. Sunucu 403 bile demez, token'ı hiç
   tanımaz. Rolün token'dan okunmasının güvenli olmasının nedeni budur.
3. **alg=none saldırısı:** başlık `{"alg":"none"}` yapılır, imza silinir -> 401. Sunucu yalnız
   HS256 kabul eder.

Son istek ("Kontrol: geçerli token -> 200") aynı token'ın kurcalanmadan kabul edildiğini gösterir.

### Canlı gösterim adımları (yaklaşık 2 dakika)

1. Postman'da "Misafir girişi"ni gönderin. Yanıttaki `accessToken`'ı gösterin: üç parça, noktayla ayrılmış.
2. "Kurcalanmış JWT: rol ADMIN yapıldı" isteğinin **Pre-request** sekmesini açın. Gövdenin
   base64url'den çözülüp `role` alanının değiştirildiğini anlatın.
3. **Send.** 401 `UNAUTHENTICATED` gelir.
4. Nedenini anlatın: imza = HMAC-SHA256(başlık.gövde, gizli anahtar). Anahtar yalnız sunucudadır
   (`JWT_SECRET_BASE64`, Mac'teki `.env`). Gövde değişince imza tutmaz, saldırgan anahtarı
   bilmeden yeni imza üretemez.
5. "Misafir -> yönetici raporu: 403"ü gönderin. Geçerli token ama yanlış rol -> 403. 401 ile 403
   arasındaki farkı vurgulayın: 401 "seni tanımıyorum", 403 "tanıyorum ama yetkin yok".

Token'ı jwt.io gibi dış sitelere yapıştırmayın. Gösterim Postman'ın içinde yapılır.

Kodda: `security/JwtTokenService` (üretim: `sub`, `role`, `iss`, `exp`), `security/JwtConfig`
(doğrulama), birim testi `JwtTokenServiceTest.tamperedTokenIsRejected`.

## 6. Güncel sayılar (16. gün sonu)

Hocanın yazdığı sayılar daha erken bir duruma ait. Bugünkü durum (`database/migrations`):

| Nesne | Sayı |
| --- | --- |
| Tablo | 24 |
| Trigger | 8 |
| Stored procedure | 13 |
| Fonksiyon | 8 |
| View | 4 |
| İndeks (V010 performans indeksleri 14 + diğerleri) | 17 |
| Backend birim testi | 114 |
| SQL test dosyası | 14 |
| Postman isteği | 32 |

## 7. Sorulabilecek ek sorular

- **E-posta neden ödemeyle birlikte gönderilmiyor?** Outbox deseni. Ödeme transaction'ı
  e-postayı `email_outbox`'a yazar, `EmailOutboxJob` dakikada bir gönderir. Gmail çökse bile onay
  geri alınmaz. Ödeme geri alınırsa kuyruk satırı da oluşmaz. 3 başarısız denemede `FAILED` olur.
- **İki backend kopyası aynı e-postayı gönderebilir mi?** Hayır. Sahiplenme tek bir
  `UPDATE TOP(n) ... OUTPUT` cümlesidir, `READPAST` kilitli satırı atlar
  (`database/tests/13_email_outbox.sql`).
- **Aynı odaya aynı anda iki istek gelirse?** Biri kilidi alır. Diğeri ya başka boş odaya düşer ya
  da 409 alır. `room_night_locks`'un (oda, gece) birincil anahtarı veritabanı düzeyinde son
  güvencedir.
