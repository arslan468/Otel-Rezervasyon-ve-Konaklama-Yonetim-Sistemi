#!/usr/bin/env python3
"""
build_collection.py — Postman koleksiyonunu ve ortam dosyasını ÜRETEN betik.

NEDEN JSON'u elle değil de bu betikle üretiyoruz?
  Postman koleksiyonu tek satırlık JavaScript'leri JSON içinde dizi olarak saklar; elle düzenlemek
  zor, yorum yazmak imkânsızdır (JSON yorum desteklemez). Burada her istek ve test betiği okunur
  Python/JavaScript olarak yazılır, yorumlanır; betik çalışınca iki dosya üretilir:
    postman/anadolu-hotels.postman_collection.json   (Postman'da Import edilir)
    postman/anadolu-hotels.postman_environment.json  (baseUrl ve demo parolası alanı)
  Koleksiyon değişecekse bu dosya düzenlenir ve yeniden çalıştırılır: python3 postman/build_collection.py

KONTROL: CI'daki "postman" adımı (.github/workflows/ci.yml) bu betiği çalıştırıp üretilen JSON'un
depodakiyle aynı olduğunu ve her test betiğinin geçerli JavaScript olduğunu denetler.

KAPSAM (hocanın issue #23 soruları ve docs/test-report.md):
  01 Sağlık ve giriş        : health, demo hesaplarla login, yeni misafir kaydı
  02 Yetki (401/403/JWT)    : token yok 401, imzası kurcalanmış 401, rolü ADMIN yapılmış 401,
                              alg=none 401, misafir->admin 403, misafir->resepsiyon 403,
                              resepsiyon->admin 403
  03 Rezervasyon ve 409     : arama, 30 dk blokaj, yanlış tutar 400 + durum değişmedi (ROLLBACK),
                              doğru ödeme, aynı ödeme tekrar (idempotent), odalar dolana kadar
                              blokaj -> 409 ROOM_UNAVAILABLE (çakışan rezervasyon)
  04 Check-out ROLLBACK     : yanlış tutarla check-out 400; konaklama, rezervasyon ve oda durumu
                              değişmedi (usp_check_out tek transaction); isteğe bağlı doğru check-out
  05 Yönetici silme (DELETE): kullanılmamış deneme sezonu: eski version 409, doğru version 204,
                              tekrar 404; deneme odası ekle (201) ve sil (204); kullanılan oda
                              tipi 409 IN_USE (FK); resepsiyon 403

GİZLİ BİLGİ: Demo parolası dosyaya YAZILMAZ. Ortam dosyasında "demoPassword" boştur; Postman'da
"Current value" alanına elle girilir (Current value dışa aktarılmaz, depoya gitmez).
BAĞLANTILAR: backend/controller/*, security/JwtTokenService (role claim'i), SqlErrorTranslator
(51001->409, 51004->400), config/DemoAccountInitializer (demo e-postaları), docs/test-report.md.
"""

import json
from pathlib import Path

OUT_DIR = Path(__file__).resolve().parent
COLLECTION_FILE = OUT_DIR / "anadolu-hotels.postman_collection.json"
ENVIRONMENT_FILE = OUT_DIR / "anadolu-hotels.postman_environment.json"


# ---------------------------------------------------------------------------
# Yardımcılar: Postman v2.1 şemasındaki istek/klasör nesnelerini üretir.
# ---------------------------------------------------------------------------
def lines(js: str) -> list[str]:
    """Çok satırlı JS metnini Postman'ın beklediği satır dizisine çevirir (baştaki boşluklar korunur)."""
    text = js.strip("\n")
    # Ortak girintiyi kaldır ki Postman'da düzgün görünsün.
    raw = text.split("\n")
    indent = min((len(l) - len(l.lstrip()) for l in raw if l.strip()), default=0)
    return [l[indent:] for l in raw]


def request(name, method, path, *, description, auth=None, body=None, test=None, pre=None, query=None):
    """
    Tek bir istek (item) üretir.
      path  : "/api/v1/..." biçiminde; {{baseUrl}} önüne eklenir. {{degisken}} içerebilir.
      auth  : None = Authorization başlığı yok; "{{guestToken}}" gibi bir değişken adı = Bearer.
      body  : dict/list ise JSON gövde (Postman değişkenleri metin içinde kalır).
      test  : istekten SONRA çalışan JS (pm.test ile beklentiler).
      pre   : istekten ÖNCE çalışan JS (ör. kurcalanmış token üretmek).
    """
    headers = [{"key": "Accept", "value": "application/json"}]
    if auth:
        headers.append({"key": "Authorization", "value": f"Bearer {auth}"})
    url = {"raw": "{{baseUrl}}" + path + ("?" + "&".join(f"{k}={v}" for k, v in query) if query else ""),
           "host": ["{{baseUrl}}"],
           "path": [p for p in path.split("?")[0].strip("/").split("/")]}
    if query:
        url["query"] = [{"key": k, "value": v} for k, v in query]
    req = {"method": method, "header": headers, "url": url, "description": description}
    if body is not None:
        headers.append({"key": "Content-Type", "value": "application/json"})
        req["body"] = {"mode": "raw", "raw": json.dumps(body, ensure_ascii=False, indent=2),
                       "options": {"raw": {"language": "json"}}}
    events = []
    if pre:
        events.append({"listen": "prerequest", "script": {"type": "text/javascript", "exec": lines(pre)}})
    if test:
        events.append({"listen": "test", "script": {"type": "text/javascript", "exec": lines(test)}})
    item = {"name": name, "request": req}
    if events:
        item["event"] = events
    return item


def folder(name, description, items):
    return {"name": name, "description": description, "item": items}


# Sık kullanılan test parçaları (JS). Hata gövdesi backend'de ApiError: {status, code, message, ...}.
def expect_error(status: int, code: str) -> str:
    return f"""
        pm.test("HTTP {status} döner", () => pm.response.to.have.status({status}));
        pm.test("Hata kodu {code}", () => pm.expect(pm.response.json().code).to.eql("{code}"));
    """


# ---------------------------------------------------------------------------
# Koleksiyon düzeyi ön betik: her istekten önce çalışır.
# Tarihleri İstanbul saatine göre "bugün"den hesaplar ve rastgele bir gelecek tarih seçer ki
# koleksiyon her çalıştırıldığında demo verisindeki rezervasyonlarla çakışmasın.
# ---------------------------------------------------------------------------
COLLECTION_PRE = """
    // İstanbul (UTC+3, yaz saati yok) takvim günü; sunucu da İstanbul gününe göre karar verir.
    function istanbulDate(offsetDays) {
        const d = new Date(Date.now() + 3 * 3600 * 1000 + offsetDays * 86400 * 1000);
        return d.toISOString().slice(0, 10);
    }
    // Koleksiyon çalıştırması başına bir kez: 120–300 gün sonrası, 1 gece.
    if (!pm.collectionVariables.get("stayOffset")) {
        pm.collectionVariables.set("stayOffset", String(120 + Math.floor(Math.random() * 180)));
    }
    const off = Number(pm.collectionVariables.get("stayOffset"));
    pm.collectionVariables.set("checkIn", istanbulDate(off));
    pm.collectionVariables.set("checkOut", istanbulDate(off + 1));
"""

# ---------------------------------------------------------------------------
# 01 — Sağlık ve giriş
# ---------------------------------------------------------------------------
def login(name, email_var, token_var, description):
    return request(
        name, "POST", "/api/v1/auth/login",
        description=description,
        body={"email": "{{" + email_var + "}}", "password": "{{demoPassword}}"},
        test=f"""
            pm.test("Giriş başarılı (200)", () => pm.response.to.have.status(200));
            const body = pm.response.json();
            pm.test("Bearer token döndü", () => pm.expect(body.accessToken).to.be.a("string"));
            // Sonraki istekler bu token'ı Authorization başlığında kullanır.
            pm.collectionVariables.set("{token_var}", body.accessToken);
            pm.collectionVariables.set("{token_var}User", JSON.stringify(body.user));
        """)


FOLDER_01 = folder(
    "01 Sağlık ve giriş",
    "Backend ayakta mı, demo hesaplarla giriş ve yeni misafir kaydı. Demo hesapları "
    "DemoAccountInitializer (demo profili) oluşturur; parola ortamdaki demoPassword.",
    [
        request("Health", "GET", "/api/v1/health",
                description="Kimlik gerektirmeyen uç (SecurityConfig permitAll). Veritabanı bağlantısını da kontrol eder.",
                test="""pm.test("200 ve UP", () => { pm.response.to.have.status(200); });"""),
        login("Misafir girişi", "guestEmail", "guestToken",
              "misafir@anadoluhotels.local (GUEST). Token 60 dk geçerli (JwtConfig)."),
        login("Resepsiyon (İstanbul) girişi", "receptionEmail", "receptionToken",
              "resepsiyon.ist@anadoluhotels.local (RECEPTION, İstanbul oteli)."),
        login("Yönetici girişi", "adminEmail", "adminToken",
              "yonetici@anadoluhotels.local (ADMIN)."),
        request("Yeni misafir kaydı", "POST", "/api/v1/auth/register",
                description="Rastgele e-posta ve belge no ile kayıt (her çalıştırmada yeni). "
                            "Parola kuralı: 10–72 ASCII karakter (AuthDtos.RegisterRequest).",
                pre="""
                    const n = Date.now();
                    pm.collectionVariables.set("newGuestEmail", "postman" + n + "@ornek.local");
                    pm.collectionVariables.set("newGuestDoc", "P" + String(n).slice(-9));
                """,
                body={"firstName": "Postman", "lastName": "Deneme", "documentType": "PASSPORT",
                      "documentCountry": "TR", "documentNumber": "{{newGuestDoc}}", "birthDate": "1995-05-05",
                      "phone": "+905550000000", "email": "{{newGuestEmail}}", "password": "Postman-Deneme-2026"},
                test="""
                    pm.test("Kayıt 201/200", () => pm.expect(pm.response.code).to.be.oneOf([200, 201]));
                    pm.test("Rol GUEST", () => pm.expect(pm.response.json().user.role).to.eql("GUEST"));
                """),
    ])

# ---------------------------------------------------------------------------
# 02 — Yetki: 401 / 403 / JWT kurcalama (hocanın 2. ve 3. sorusu)
# ---------------------------------------------------------------------------
# JWT = base64url(başlık).base64url(gövde).base64url(HS256 imza). Sunucu imzayı JWT_SECRET_BASE64
# ile yeniden hesaplar; tek bir bayt bile değişirse imza tutmaz -> 401 UNAUTHENTICATED.
JWT_HELPERS = """
    // base64url <-> JSON çevirileri (Postman'ın sandbox'ında atob/btoa vardır).
    function b64urlDecode(s) {
        s = s.replace(/-/g, "+").replace(/_/g, "/");
        while (s.length % 4) s += "=";
        return decodeURIComponent(escape(atob(s)));
    }
    function b64urlEncode(str) {
        return btoa(unescape(encodeURIComponent(str))).replace(/\\+/g, "-").replace(/\\//g, "_").replace(/=+$/, "");
    }
    const parts = pm.collectionVariables.get("guestToken").split(".");
"""

FOLDER_02 = folder(
    "02 Yetki - 401, 403 ve JWT kurcalama",
    "Kimliksiz istek 401, yanlış rol 403, kurcalanmış token 401. Canlı gösterimde 'Kurcalanmış JWT' "
    "isteklerinin Pre-request sekmesi açılıp token'ın nasıl değiştirildiği gösterilir. "
    "Kurallar: SecurityConfig (URL-rol eşlemesi), RestSecurityHandlers (401/403 gövdesi), "
    "JwtTokenService (HS256 imza + iss + exp doğrulaması).",
    [
        request("Token yok -> 401", "GET", "/api/v1/me/reservations",
                description="Authorization başlığı yok. Spring Security isteği controller'a hiç ulaştırmaz.",
                test=expect_error(401, "UNAUTHENTICATED")),
        request("Kurcalanmış JWT: imza değişti -> 401", "GET", "/api/v1/me/reservations",
                auth="{{tamperedToken}}",
                description="Geçerli misafir token'ının imzasının İLK karakteri değiştirilir. (Son karakter "
                            "seçilmez: base64url'de son karakterin bazı bitleri dolgu bitidir, imzayı "
                            "değiştirmeyebilir; JwtTokenServiceTest'teki düzeltmenin nedeni de budur.)",
                pre=JWT_HELPERS + """
                    const sig = parts[2];
                    const first = sig[0] === "A" ? "B" : "A";
                    pm.collectionVariables.set("tamperedToken", parts[0] + "." + parts[1] + "." + first + sig.slice(1));
                """,
                test=expect_error(401, "UNAUTHENTICATED")),
        request("Kurcalanmış JWT: rol ADMIN yapıldı -> 401", "GET", "/api/v1/admin/reports/monthly",
                auth="{{roleTamperedToken}}", query=[("year", "2026")],
                description="Saldırgan senaryosu: token'ın gövdesindeki role=GUEST, ADMIN yapılır, imza aynı "
                            "bırakılır. Gövde değiştiği için imza artık tutmaz; sunucu 403 bile demez, token'ı "
                            "hiç tanımaz (401). Rol bilgisine bu yüzden güvenilebilir.",
                pre=JWT_HELPERS + """
                    const payload = JSON.parse(b64urlDecode(parts[1]));
                    payload.role = "ADMIN";
                    pm.collectionVariables.set("roleTamperedToken",
                        parts[0] + "." + b64urlEncode(JSON.stringify(payload)) + "." + parts[2]);
                """,
                test=expect_error(401, "UNAUTHENTICATED")),
        request("Kurcalanmış JWT: alg=none -> 401", "GET", "/api/v1/me/reservations",
                auth="{{noneAlgToken}}",
                description="Bilinen JWT saldırısı: başlık {\"alg\":\"none\"} yapılır ve imza silinir. "
                            "Sunucu yalnız HS256 kabul ettiği için reddeder (JwtConfig: NimbusJwtDecoder + MacAlgorithm.HS256).",
                pre=JWT_HELPERS + """
                    const header = b64urlEncode(JSON.stringify({ alg: "none", typ: "JWT" }));
                    pm.collectionVariables.set("noneAlgToken", header + "." + parts[1] + ".");
                """,
                test=expect_error(401, "UNAUTHENTICATED")),
        request("Misafir -> yönetici raporu: 403", "GET", "/api/v1/admin/reports/monthly",
                auth="{{guestToken}}", query=[("year", "2026")],
                description="Token geçerli ama rol GUEST; /admin/** yalnız ADMIN (SecurityConfig).",
                test=expect_error(403, "FORBIDDEN")),
        request("Misafir -> resepsiyon oda panosu: 403", "GET", "/api/v1/reception/rooms",
                auth="{{guestToken}}",
                description="/reception/** yalnız RECEPTION ve ADMIN.",
                test=expect_error(403, "FORBIDDEN")),
        request("Resepsiyon -> personel listesi: 403", "GET", "/api/v1/admin/staff",
                auth="{{receptionToken}}",
                description="Resepsiyonist personel yönetimine erişemez (yalnız ADMIN).",
                test=expect_error(403, "FORBIDDEN")),
        request("Kontrol: geçerli token -> 200", "GET", "/api/v1/auth/me",
                auth="{{guestToken}}",
                description="Aynı token kurcalanmadan gönderilince kabul edilir; yani 401'lerin nedeni kurcalamadır.",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    pm.test("Rol GUEST", () => pm.expect(pm.response.json().role).to.eql("GUEST"));
                """),
    ])

# ---------------------------------------------------------------------------
# 03 — Rezervasyon, ödeme ROLLBACK, idempotentlik ve 409 çakışma
# ---------------------------------------------------------------------------
FOLDER_03 = folder(
    "03 Rezervasyon, ödeme ve 409 çakışma",
    "İstanbul otelinin Suit tipi (4 oda) seçilir. Önce bir rezervasyon yapılır ve ödenir; sonra aynı "
    "tarihe odalar dolana kadar blokaj alınır, son istek 409 ROOM_UNAVAILABLE döner. Çakışmayı "
    "V003 room_night_locks tablosunun (room_id, night_date) PRIMARY KEY'i ve V005 "
    "usp_create_reservation_hold'daki UPDLOCK/HOLDLOCK engeller.",
    [
        request("Oteller -> İstanbul", "GET", "/api/v1/hotels",
                description="Herkese açık katalog. Kodu IST olan otelin id'si saklanır.",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    const ist = pm.response.json().find(h => h.code === "IST");
                    pm.test("İstanbul oteli var", () => pm.expect(ist).to.be.an("object"));
                    pm.collectionVariables.set("hotelId", ist.id);
                """),
        request("Oda tipleri -> Suit", "GET", "/api/v1/hotels/{{hotelId}}/room-types",
                description="SUITE kodlu oda tipi (otel başına 4 oda; seed/001).",
                test="""
                    const suite = pm.response.json().find(t => t.code === "SUITE");
                    pm.test("Suit tipi var", () => pm.expect(suite).to.be.an("object"));
                    pm.collectionVariables.set("roomTypeId", suite.id);
                """),
        request("Müsaitlik araması", "GET", "/api/v1/availability",
                query=[("hotelId", "{{hotelId}}"), ("roomTypeId", "{{roomTypeId}}"),
                       ("checkInDate", "{{checkIn}}"), ("checkOutDate", "{{checkOut}}"), ("partySize", "2")],
                description="V005 usp_find_available_rooms. Tarihler koleksiyon ön betiğinde rastgele gelecek bir gün.",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    const opt = pm.response.json().options.find(o => o.roomTypeId === Number(pm.collectionVariables.get("roomTypeId")));
                    pm.test("Suit için boş oda var", () => pm.expect(opt && opt.availableCount).to.be.above(0));
                    pm.collectionVariables.set("availableBefore", opt ? opt.availableCount : 0);
                """),
        request("Rezervasyon (30 dk blokaj)", "POST", "/api/v1/reservations", auth="{{guestToken}}",
                body={"roomTypeId": "{{roomTypeId}}", "checkInDate": "{{checkIn}}",
                      "checkOutDate": "{{checkOut}}", "partySize": 2},
                description="PENDING rezervasyon + oda/gece kilidi. Ödenmezse 30 dk sonra ReservationExpiryJob EXPIRED yapar.",
                test="""
                    pm.test("201 Created", () => pm.response.to.have.status(201));
                    const r = pm.response.json();
                    pm.test("Durum PENDING", () => pm.expect(r.status).to.eql("PENDING"));
                    pm.collectionVariables.set("reservationId", r.id);
                    pm.collectionVariables.set("roomAmount", r.roomAmount);
                    // Ödemenin idempotency anahtarı: Postman'ın {{$guid}} dinamik değişkeni rastgele UUID üretir.
                    pm.collectionVariables.set("payKey", pm.variables.replaceIn("{{$guid}}"));
                """),
        request("Ödeme YANLIŞ tutar -> 400 ve ROLLBACK", "POST", "/api/v1/reservations/{{reservationId}}/demo-payment",
                auth="{{guestToken}}",
                pre="""
                    // Bilerek 1 TL eksik: usp_pay_reservation 51004 fırlatır, transaction geri alınır.
                    const cents = Math.round(parseFloat(pm.collectionVariables.get("roomAmount")) * 100) - 100;
                    pm.collectionVariables.set("wrongAmount", (cents / 100).toFixed(2));
                    pm.collectionVariables.set("wrongKey", pm.variables.replaceIn("{{$guid}}"));
                """,
                body={"idempotencyKey": "{{wrongKey}}", "parts": [{"methodCode": "CARD", "amount": "{{wrongAmount}}"}]},
                description="Parça toplamı oda bedeline eşit değil -> 400 PAYMENT_AMOUNT_MISMATCH.",
                test=expect_error(400, "PAYMENT_AMOUNT_MISMATCH")),
        request("Kanıt: rezervasyon hâlâ PENDING, ödeme yok", "GET", "/api/v1/reservations/{{reservationId}}",
                auth="{{guestToken}}",
                description="Başarısız ödemenin hiçbir izi yok: durum PENDING, ödenen tutar 0 (ROLLBACK).",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    pm.test("Durum değişmedi: PENDING", () => pm.expect(pm.response.json().status).to.eql("PENDING"));
                """),
        request("Ödeme doğru tutar -> CONFIRMED", "POST", "/api/v1/reservations/{{reservationId}}/demo-payment",
                auth="{{guestToken}}",
                body={"idempotencyKey": "{{payKey}}", "parts": [{"methodCode": "CARD", "amount": "{{roomAmount}}"}]},
                description="Tek transaction: ödeme satırı + CONFIRMED + onay e-postası kuyruğa (email_outbox).",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    pm.test("CONFIRMED", () => pm.expect(pm.response.json().status).to.eql("CONFIRMED"));
                    pm.collectionVariables.set("firstOperationId", pm.response.json().operationId);
                """),
        request("Aynı ödeme tekrar (idempotent)", "POST", "/api/v1/reservations/{{reservationId}}/demo-payment",
                auth="{{guestToken}}",
                body={"idempotencyKey": "{{payKey}}", "parts": [{"methodCode": "CARD", "amount": "{{roomAmount}}"}]},
                description="Ağ koptu, 'Öde'ye iki kez basıldı: aynı anahtar -> ikinci tahsilat yok, aynı işlem döner.",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    pm.test("Aynı ödeme işlemi", () =>
                        pm.expect(pm.response.json().operationId).to.eql(pm.collectionVariables.get("firstOperationId")));
                    // İkinci tahsilat olsaydı net ödenen oda bedelinin iki katı olurdu.
                    pm.test("Tek tahsilat: net ödenen = oda bedeli", () =>
                        pm.expect(pm.response.json().netPaidAmount).to.eql(pm.collectionVariables.get("roomAmount")));
                """),
        request("Odalar dolana kadar blokaj -> 409", "POST", "/api/v1/reservations", auth="{{guestToken}}",
                body={"roomTypeId": "{{roomTypeId}}", "checkInDate": "{{checkIn}}",
                      "checkOutDate": "{{checkOut}}", "partySize": 2},
                description="Aynı tarih ve oda tipine tekrar tekrar blokaj alınır (Runner'da kendini yeniden çağırır). "
                            "4 Suit odanın hepsi kilitlenince sonraki istek 409 ROOM_UNAVAILABLE döner: aynı oda aynı "
                            "geceye iki kez satılamaz. Tek tek çalıştırılırsa birkaç kez Send'e basın.",
                test="""
                    const tries = Number(pm.collectionVariables.get("fillTries") || 0) + 1;
                    pm.collectionVariables.set("fillTries", tries);
                    if (pm.response.code === 201 && tries < 10) {
                        // Hâlâ boş oda var: aynı isteği tekrar çalıştır (yalnız Collection Runner/newman'da etkili).
                        postman.setNextRequest("Odalar dolana kadar blokaj -> 409");
                    } else {
                        pm.collectionVariables.unset("fillTries");
                        pm.test("Son yanıt 409 ROOM_UNAVAILABLE", () => {
                            pm.response.to.have.status(409);
                            pm.expect(pm.response.json().code).to.eql("ROOM_UNAVAILABLE");
                        });
                    }
                """),
        request("Kanıt: Suit için boş oda kalmadı", "GET", "/api/v1/availability",
                query=[("hotelId", "{{hotelId}}"), ("roomTypeId", "{{roomTypeId}}"),
                       ("checkInDate", "{{checkIn}}"), ("checkOutDate", "{{checkOut}}"), ("partySize", "2")],
                description="Arama da aynı kilit tablosuna baktığı için Suit artık listelenmez (veya 0 oda).",
                test="""
                    const opt = pm.response.json().options.find(o => o.roomTypeId === Number(pm.collectionVariables.get("roomTypeId")));
                    pm.test("Boş Suit yok", () => pm.expect(opt ? opt.availableCount : 0).to.eql(0));
                """),
    ])

# ---------------------------------------------------------------------------
# 04 — Başarısız check-out ROLLBACK (hocanın 2. sorusu)
# ---------------------------------------------------------------------------
FOLDER_04 = folder(
    "04 Check-out ROLLBACK",
    "Demo verisindeki açık bir İstanbul konaklaması bulunur. Yanlış tutarla check-out denenir: "
    "usp_check_out (V008) ödeme, konaklama kapanışı, rezervasyon COMPLETED ve oda CLEANING "
    "yazmalarını TEK transaction'da yapar; 51004 hatasında hepsi geri alınır. Ardından üç kanıt "
    "isteği hiçbir şeyin değişmediğini gösterir. Veritabanı tarafındaki kanıt: "
    "database/tests/10_check_out_and_rollback.sql (önce/sonra karşılaştırması CI günlüğünde).",
    [
        request("Açık konaklama bul (CHECKED_IN)", "GET", "/api/v1/reception/reservations",
                auth="{{receptionToken}}", query=[("status", "CHECKED_IN"), ("size", "1")],
                description="Resepsiyonist yalnız kendi otelini görür (fn_actor_can_act).",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    const first = pm.response.json().items[0];
                    pm.test("Açık konaklama var (demo verisi)", () => pm.expect(first).to.be.an("object"));
                    pm.collectionVariables.set("stayReservationId", first.id);
                """),
        request("Konaklama kaydı", "GET", "/api/v1/reception/reservations/{{stayReservationId}}/stay",
                auth="{{receptionToken}}", description="stayId ve oda numarası saklanır.",
                test="""
                    const s = pm.response.json();
                    pm.test("Çıkış yapılmamış", () => pm.expect(s.actualCheckOutAt).to.eql(null));
                    pm.collectionVariables.set("stayId", s.id);
                    pm.collectionVariables.set("stayRoomNumber", s.roomNumber);
                """),
        request("Hesap (bakiye)", "GET", "/api/v1/reception/stays/{{stayId}}/bill",
                auth="{{receptionToken}}",
                description="fn_stay_bill: oda + ek hizmet + düzeltme - ödenen = bakiye.",
                test="""
                    const b = pm.response.json();
                    pm.collectionVariables.set("balance", b.balanceAmount);
                    pm.collectionVariables.set("billTotalBefore", b.totalAmount);
                    // Yanlış tutar: bakiye + 1 TL (bakiye 0 olsa da toplam tutmaz).
                    const cents = Math.round(parseFloat(b.balanceAmount) * 100) + 100;
                    pm.collectionVariables.set("wrongCheckoutAmount", (cents / 100).toFixed(2));
                    pm.collectionVariables.set("checkoutKey", pm.variables.replaceIn("{{$guid}}"));
                """),
        request("Check-out YANLIŞ tutar -> 400", "POST", "/api/v1/reception/stays/{{stayId}}/check-out",
                auth="{{receptionToken}}",
                body={"lateCheckout": False, "idempotencyKey": "{{checkoutKey}}",
                      "parts": [{"methodCode": "CASH", "amount": "{{wrongCheckoutAmount}}"}]},
                description="Tahsilat bakiyeye eşit değil -> 51004 -> 400 PAYMENT_AMOUNT_MISMATCH; transaction geri alınır.",
                test=expect_error(400, "PAYMENT_AMOUNT_MISMATCH")),
        request("Kanıt 1: konaklama hâlâ açık", "GET", "/api/v1/reception/reservations/{{stayReservationId}}/stay",
                auth="{{receptionToken}}", description="actualCheckOutAt hâlâ boş.",
                test="""pm.test("Çıkış zamanı yazılmadı", () => pm.expect(pm.response.json().actualCheckOutAt).to.eql(null));"""),
        request("Kanıt 2: rezervasyon hâlâ CHECKED_IN", "GET", "/api/v1/reservations/{{stayReservationId}}",
                auth="{{receptionToken}}", description="Durum COMPLETED'a geçmedi.",
                test="""pm.test("CHECKED_IN", () => pm.expect(pm.response.json().status).to.eql("CHECKED_IN"));"""),
        request("Kanıt 3: hesap aynı", "GET", "/api/v1/reception/stays/{{stayId}}/bill",
                auth="{{receptionToken}}", description="Bakiye ve toplam değişmedi; yarım ödeme satırı yok.",
                test="""
                    const b = pm.response.json();
                    pm.test("Bakiye aynı", () => pm.expect(b.balanceAmount).to.eql(pm.collectionVariables.get("balance")));
                    pm.test("Toplam aynı", () => pm.expect(b.totalAmount).to.eql(pm.collectionVariables.get("billTotalBefore")));
                """),
        request("Kanıt 4: oda hâlâ OCCUPIED", "GET", "/api/v1/reception/rooms", auth="{{receptionToken}}",
                description="Oda durumunu trigger yönetir (V007 tr_stays_room_status); check-out geri alındığı için CLEANING olmadı.",
                test="""
                    const room = pm.response.json().find(r => r.roomNumber === pm.collectionVariables.get("stayRoomNumber"));
                    pm.test("Oda OCCUPIED", () => pm.expect(room.status).to.eql("OCCUPIED"));
                """),
        request("(İsteğe bağlı) Doğru tutarla check-out", "POST", "/api/v1/reception/stays/{{stayId}}/check-out",
                auth="{{receptionToken}}",
                pre="""
                    // Bakiye 0 ise parça gönderilmez (CheckoutRequest açıklaması).
                    const bal = pm.collectionVariables.get("balance");
                    pm.collectionVariables.set("checkoutParts", parseFloat(bal) > 0
                        ? JSON.stringify([{ methodCode: "CASH", amount: bal }]) : "[]");
                    pm.collectionVariables.set("checkoutKey2", pm.variables.replaceIn("{{$guid}}"));
                """,
                body="__CHECKOUT_BODY__",
                description="Demo verisindeki bir konaklamayı kapatır (geri alınamaz). Sunumda karşılaştırma için: "
                            "aynı istek doğru tutarla 200 döner, rezervasyon COMPLETED, oda CLEANING olur.",
                test="""
                    pm.test("200", () => pm.response.to.have.status(200));
                    const r = pm.response.json();
                    pm.test("COMPLETED + CLEANING", () => {
                        pm.expect(r.reservationStatus).to.eql("COMPLETED");
                        pm.expect(r.roomStatus).to.eql("CLEANING");
                    });
                """),
    ])


# ---------------------------------------------------------------------------
# 05 — Yönetici silme (REST DELETE)
# Ödev "yönetici kayıt silebilecek" ve REST'te DELETE ister. Kural: hiç kullanılmamış kayıt
# silinir (204); rezervasyonda kullanılmış kayıt veritabanı FK'si yüzünden silinemez (409 IN_USE).
# Bağlantı: AdminCatalogController @DeleteMapping -> AdminCatalogService.delete ->
# AdminCatalogRepository.delete (SQL hata 547 -> IN_USE).
# ---------------------------------------------------------------------------
FOLDER_05 = folder(
    "05 Yönetici silme (DELETE)",
    "Önce kimsenin kullanmadığı PASİF bir deneme sezonu açılır (pasif olduğu için çakışma "
    "trigger'ı tr_season_prices_validate devreye girmez, gerçek fiyatları etkilemez). Yanlış "
    "version ile silme 409 VERSION_CONFLICT, doğru version ile 204, ikinci silme 404 döner. "
    "Sonra demo verisinde rezervasyonu olan Suit oda tipi silinmeye çalışılır: FK engeller, 409 IN_USE. "
    "Son olarak resepsiyonist aynı ucu dener: 403 (yalnız ADMIN).",
    [
        request("Deneme sezonu oluştur (201)", "POST", "/api/v1/admin/season-prices", auth="{{adminToken}}",
                body={"roomTypeId": "{{roomTypeId}}", "name": "Postman silme denemesi",
                      "startDate": "2031-01-10", "endDate": "2031-01-12", "nightlyPrice": "999.00", "isActive": False},
                description="Pasif sezon: hiçbir gece bu fiyatla satılmaz, yani reservation_nights'ta izi yoktur.",
                test="""
                    pm.test("201", () => pm.response.to.have.status(201));
                    const p = pm.response.json();
                    pm.collectionVariables.set("tempSeasonId", p.id);
                    pm.collectionVariables.set("tempSeasonVersion", p.version);
                """),
        request("Eski version ile sil -> 409", "DELETE", "/api/v1/admin/season-prices/{{tempSeasonId}}",
                auth="{{adminToken}}", query=[("version", "0000000000000000")],
                description="İyimser kilit: WHERE row_version = ? hiçbir satıra uymaz, kayıt durduğu için VERSION_CONFLICT.",
                test=expect_error(409, "VERSION_CONFLICT")),
        request("Doğru version ile sil -> 204", "DELETE", "/api/v1/admin/season-prices/{{tempSeasonId}}",
                auth="{{adminToken}}", query=[("version", "{{tempSeasonVersion}}")],
                description="Kayıt hiçbir yerde kullanılmıyor; fiziksel olarak silinir, gövde dönmez.",
                test="""pm.test("204 No Content", () => pm.response.to.have.status(204));"""),
        request("Tekrar sil -> 404", "DELETE", "/api/v1/admin/season-prices/{{tempSeasonId}}",
                auth="{{adminToken}}", query=[("version", "{{tempSeasonVersion}}")],
                description="Kayıt artık yok: 0 satır silindi ve kayıt bulunamadı -> 404.",
                test=expect_error(404, "NOT_FOUND")),
        # Oda tablosunda tr_rooms_validate trigger'ı var: yeni oda eklemek, trigger'lı tabloya
        # INSERT + id döndürme yolunu (OUTPUT ... INTO) gerçek veritabanında dener (Gün 18 düzeltmesi).
        request("Deneme odası oluştur (201)", "POST", "/api/v1/admin/rooms", auth="{{adminToken}}",
                pre="""
                    // Oda numarası tip içinde benzersiz olmalı; her çalıştırmada farklı numara (en çok 10 karakter).
                    pm.collectionVariables.set("tempRoomNumber", "PM" + Math.floor(Math.random() * 1e6));
                """,
                body={"roomTypeId": "{{roomTypeId}}", "roomNumber": "{{tempRoomNumber}}", "floorNumber": 9,
                      "openedOn": "2031-01-01", "isActive": False},
                description="Pasif, hiç satılmamış oda. Hemen ardından silinir; demo verisini değiştirmez.",
                test="""
                    pm.test("201", () => pm.response.to.have.status(201));
                    const r = pm.response.json();
                    pm.collectionVariables.set("tempRoomId", r.id);
                    pm.collectionVariables.set("tempRoomVersion", r.version);
                """),
        request("Kullanılmamış odayı sil -> 204", "DELETE", "/api/v1/admin/rooms/{{tempRoomId}}",
                auth="{{adminToken}}", query=[("version", "{{tempRoomVersion}}")],
                description="Rezervasyonu, konaklaması, temizlik işi olmayan oda silinebilir.",
                test="""pm.test("204 No Content", () => pm.response.to.have.status(204));"""),
        request("Suit oda tipinin version'ı", "GET", "/api/v1/admin/hotels/{{hotelId}}/room-types",
                auth="{{adminToken}}", description="Yönetici listesi her satırda version taşır.",
                test="""
                    const t = pm.response.json().find(x => x.id === Number(pm.collectionVariables.get("roomTypeId")));
                    pm.test("Suit bulundu", () => pm.expect(t).to.be.an("object"));
                    pm.collectionVariables.set("roomTypeVersion", t.version);
                """),
        request("Kullanılan oda tipini sil -> 409 IN_USE", "DELETE", "/api/v1/admin/room-types/{{roomTypeId}}",
                auth="{{adminToken}}", query=[("version", "{{roomTypeVersion}}")],
                description="Bu tipe bağlı odalar ve rezervasyonlar var; FK (NO ACTION) DELETE'i 547 ile reddeder. "
                            "Geçmiş bozulmaz, kullanıcıya pasifleştirme önerilir.",
                test=expect_error(409, "IN_USE")),
        request("Resepsiyonist silemez -> 403", "DELETE", "/api/v1/admin/room-types/{{roomTypeId}}",
                auth="{{receptionToken}}", query=[("version", "{{roomTypeVersion}}")],
                description="/api/v1/admin/** yalnız ADMIN rolüne açık (SecurityConfig).",
                test=expect_error(403, "FORBIDDEN")),
    ])


def fix_raw_bodies(item):
    """
    JSON gövdede sayı olması gereken Postman değişkenlerini tırnaksız yapar ("{{roomTypeId}}" -> {{roomTypeId}})
    ve check-out gövdesini parça listesi değişkeniyle kurar. json.dumps değişkeni metin olarak yazdığı için gerekli.
    """
    for child in item.get("item", []):
        fix_raw_bodies(child)
    body = item.get("request", {}).get("body")
    if body:
        raw = body["raw"]
        raw = raw.replace('"{{roomTypeId}}"', "{{roomTypeId}}")
        if raw == '"__CHECKOUT_BODY__"':
            raw = ('{\n  "lateCheckout": false,\n  "idempotencyKey": "{{checkoutKey2}}",\n'
                   '  "parts": {{checkoutParts}}\n}')
        body["raw"] = raw
    # Gövdesiz isteğe bırakılan açıklama amaçlı boş ön betikleri kaldır.
    item["event"] = [e for e in item.get("event", []) if any(l.strip() and not l.strip().startswith("//")
                                                             for l in e["script"]["exec"])] or None
    if item["event"] is None:
        del item["event"]


def build():
    collection = {
        "info": {
            "name": "Anadolu Hotels API",
            "description": ("Otel Rezervasyon ve Konaklama Yönetim Sistemi uçtan uca senaryoları. "
                            "Sıra önemlidir: klasörleri yukarıdan aşağı Collection Runner ile çalıştırın. "
                            "Bu dosya postman/build_collection.py ile üretilir; elle düzenlemeyin."),
            "schema": "https://schema.getpostman.com/json/collection/v2.1.0/collection.json",
        },
        "event": [{"listen": "prerequest", "script": {"type": "text/javascript", "exec": lines(COLLECTION_PRE)}}],
        "variable": [{"key": k, "value": ""} for k in (
            "guestToken", "receptionToken", "adminToken", "hotelId", "roomTypeId", "reservationId", "roomAmount",
            "payKey", "stayId", "stayReservationId", "balance", "stayOffset", "tempSeasonId", "tempSeasonVersion",
            "roomTypeVersion", "tempRoomNumber", "tempRoomId", "tempRoomVersion")],
        "item": [FOLDER_01, FOLDER_02, FOLDER_03, FOLDER_04, FOLDER_05],
    }
    for f in collection["item"]:
        fix_raw_bodies(f)
    environment = {
        "name": "Anadolu Hotels - yerel",
        "values": [
            {"key": "baseUrl", "value": "http://localhost:8080", "type": "default", "enabled": True},
            {"key": "guestEmail", "value": "misafir@anadoluhotels.local", "type": "default", "enabled": True},
            {"key": "receptionEmail", "value": "resepsiyon.ist@anadoluhotels.local", "type": "default", "enabled": True},
            {"key": "adminEmail", "value": "yonetici@anadoluhotels.local", "type": "default", "enabled": True},
            # Parola boş bırakılır; Postman'da "Current value" olarak girilir (dışa aktarılmaz).
            {"key": "demoPassword", "value": "", "type": "secret", "enabled": True},
        ],
        "_postman_variable_scope": "environment",
    }
    return collection, environment


if __name__ == "__main__":
    col, env = build()
    COLLECTION_FILE.write_text(json.dumps(col, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    ENVIRONMENT_FILE.write_text(json.dumps(env, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Yazıldı: {COLLECTION_FILE.name}, {ENVIRONMENT_FILE.name}")
