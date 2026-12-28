# Canlıya alma: Alp'in Mac'i + Docker + Cloudflare (Tunnel, Workers VPC, Pages)

Bu rehber, backend ile SQL Server'ı Alp'in Mac'inde Docker'da çalıştırıp internete açmayı anlatıyor.

**Canlı adresler**

| Ne | Adres |
| --- | --- |
| Site (frontend) | https://otel.mehmetalparslan.com.tr |
| API | https://otel-api.kazem-yapi.workers.dev (ör. `/api/v1/health`) |
| Swagger | https://otel-api.kazem-yapi.workers.dev/swagger-ui.html |

```
Tarayıcı ──HTTPS──> Cloudflare Pages (otel.mehmetalparslan.com.tr, React)
    │
    └─ API istekleri ──> Worker "otel-api" (workers.dev) ──(Workers VPC)──> Tunnel "otel-mac"
                         ──> cloudflared ──> backend:8080 ──> sqlserver:1433
                             (bu üçü Alp'in Mac'inde, docker compose)
```

**Neden bu yapı?** Cloudflare SQL Server barındırmıyor (karar: 7 Aralık, `docs/decisions.md`). Tunnel, Mac'ten Cloudflare'e dışarı doğru bir bağlantı açtığı için modemde port açmak, sabit IP almak ya da SSL sertifikası kurmak gerekmiyor. Veritabanı portu yalnızca Mac'in kendisine açık (`127.0.0.1:1433`).

**Neden `api.otel.<alan-adı>` değil?** (karar: 17 Aralık) Alan adının DNS'i Metunic'te kalıyor ve oradaki mevcut kayıtlara dokunulmuyor. Tunnel'a kendi alan adımızla genel bir adres vermek, DNS'in Cloudflare'e taşınmasını gerektirirdi. Onun yerine Tunnel'ın hiç genel adresi yok: Cloudflare'deki küçük bir Worker (`deploy/api-koprusu/`), Workers VPC bağlantısıyla tünelin içinden `backend:8080`'e ulaşıyor. Metunic'e yalnızca site için tek bir CNAME eklendi.
## Gerekenler

- Docker Desktop (Mac, Apple Silicon)
- Cloudflare hesabı (ücretsiz) ve alan adı (DNS herhangi bir sağlayıcıda olabilir; bizde Metunic)
- Python 3 (Mac'te hazır gelir): `scripts/migrate.py` için
- Depo klonu: `git clone https://github.com/arslan468/Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi.git`

## 1. Docker Desktop ayarı (Apple Silicon)

SQL Server'ın ARM imajı yok; `docker-compose.yml` bu yüzden `platform: linux/amd64` kullanıyor. Docker Desktop > Settings > General > **"Use Rosetta for x86_64/amd64 emulation on Apple Silicon"** açık olmalı. Bellek en az 4 GB olmalı (Settings > Resources).

Kontrol: `docker run --rm --platform linux/amd64 mcr.microsoft.com/mssql/server:2022-latest /opt/mssql/bin/sqlservr --version`

Çalışmazsa yedek plan Azure SQL ücretsiz katmanı (karar kaydında). O durumda sadece `DB_URL` değişir.

## 2. `.env` dosyası

Depo kökünde `.env.example`'ı `.env` olarak kopyalayın ve doldurun. `.env` Git'e girmez.

```
cp .env.example .env
```

| Değişken | Ne | Nereden |
| --- | --- | --- |
| `MSSQL_SA_PASSWORD` | SQL Server yönetici şifresi | Kendiniz üretin (büyük/küçük harf, rakam, sembol) |
| `DB_PASSWORD` | `otel_app` kullanıcısının şifresi | Kendiniz üretin, 4. adımda kullanılır |
| `JWT_SECRET_BASE64` | JWT imza anahtarı (9. gün) | `openssl rand -base64 32` |
| `FRONTEND_ORIGIN` | CORS'a izin verilen adres | `https://otel.mehmetalparslan.com.tr` |
| `CLOUDFLARE_TUNNEL_TOKEN` | Tunnel token'ı | 5. adım |

Bu değerleri sohbete, commit'e veya ekran görüntüsüne koymayın. Otomatik deploy da bu `.env` dosyasını kullanır; değerleri GitHub'a kopyalamanız gerekmez (aşağıda "Otomatik deploy").

## 3. Veritabanını başlat ve şemayı kur

```
docker compose up -d sqlserver
docker compose ps            # otel-sql "healthy" olana kadar bekleyin (~30 sn)

export MSSQL_PASSWORD="<.env'deki MSSQL_SA_PASSWORD>"
export SQLCMD="docker exec -i -e SQLCMDPASSWORD otel-sql /opt/mssql-tools18/bin/sqlcmd"
python3 scripts/migrate.py all     # bootstrap + migration'lar + seed (katalog + demo veri) + testler
```

`SQLCMD` değişkeni, Mac'e ayrıca sqlcmd kurmadan konteynerin içindeki sqlcmd'yi kullanır; CI da aynı yöntemi kullanıyor (`.github/workflows/ci.yml`).

## 4. Uygulama kullanıcısı (`otel_app`)

Backend `sa` ile değil, sadece veri okuyup yazabilen ve prosedür çalıştırabilen bir kullanıcıyla bağlanır (en az yetki ilkesi). 3. adımdaki `export`'lar açıkken bir kez çalıştırın:

```
export DB_PASSWORD="$(grep -E '^DB_PASSWORD=' .env | cut -d= -f2-)"
python3 scripts/migrate.py app-user
```

Komut `otel_app` login'ini oluşturur (varsa şifresini `.env`'deki değere günceller) ve yalnızca `db_datareader`, `db_datawriter` ve `EXECUTE` yetkisi verir. Tekrar çalıştırmak güvenlidir. CI'daki `api` işi backend'i bu kullanıcıyla başlatıp tüm Postman senaryolarını koşar, yani bu yetkiler uygulamaya yetiyor.

## 5. Cloudflare Tunnel

1. Cloudflare paneli > **Networking > Tunnels > Create Tunnel**, ad: `otel-mac`.
2. Kurulum ekranındaki komutlarda geçen token'ı (`eyJ...` ile başlayan uzun metin) `.env` içindeki `CLOUDFLARE_TUNNEL_TOKEN`'a yazın. Kurulum komutunu çalıştırmayın; cloudflared zaten compose'da (`otel-tunnel`). Ekrandaki işletim sistemi seçimi önemsiz, sadece gösterilen komutu değiştirir.
3. **Public hostname / route eklemeyin.** Tünele dışarıdan yalnızca 6. adımdaki Worker ulaşır.

## 6. Her şeyi başlat

```
docker compose --profile tunnel up -d --build
docker compose ps                                     # otel-sql healthy, otel-backend ve otel-tunnel Up
curl http://localhost:8080/api/v1/health              # {"status":"UP"}
docker logs otel-tunnel | grep Registered             # 4 bağlantı "Registered tunnel connection"
```

## 7. API köprüsü: Workers VPC + Worker

1. Cloudflare paneli > **Compute > VPC > Services > Create VPC Service**:
   ad `otel-backend`, tunnel `otel-mac`, tür **HTTP**, host `backend`, **Provide port values** > HTTP port `8080`.
   `backend`, compose ağındaki servis adıdır; cloudflared aynı ağda olduğu için bu adı çözer.
   Listede Tunnel Status **Healthy** görünmeli. Servis kimliği (Service ID) `deploy/api-koprusu/wrangler.toml`'daki `service_id`'dir.
2. Worker'ı yayınla (Wrangler girişi bir kez: `npx wrangler login`, yetki ekranında Allow):
   ```
   cd deploy/api-koprusu && npx wrangler deploy
   ```
   Çıktıdaki adres: `https://otel-api.<hesap-alt-adı>.workers.dev`. Bizde `https://otel-api.kazem-yapi.workers.dev`.
3. Kontrol: `curl https://otel-api.kazem-yapi.workers.dev/api/v1/health` -> `{"status":"UP"}`.
   Tünel veya Mac kapalıysa Worker JSON gövdeli **502** döner.

## 8. Frontend: Cloudflare Pages (doğrudan yükleme)

Pages projesi (`otel-rezervasyon`) GitHub'a bağlı değil; Mac'ten derlenip yüklenir. Bu yüzden Cloudflare'e GitHub erişimi vermek gerekmedi.

1. İlk kurulumda proje bir kez oluşturuldu: `npx wrangler pages project create otel-rezervasyon --production-branch=main --force`
   (`--force` yalnızca bu ilk komutta gerekir; Wrangler yoksa projeyi Workers'a çevirmeye çalışıyor.)
2. Yükleme (her frontend değişikliğinde): `bash scripts/pages-deploy.sh`
   Betik `VITE_API_URL=https://otel-api.kazem-yapi.workers.dev` ile derler ve `dist`'i yükler.
3. Özel alan adı: Pages projesi > Custom domains > `otel.mehmetalparslan.com.tr` > **My DNS provider (CNAME setup)**.
   Ardından Metunic > Alan adı > DNS Kayıtları > CNAME: sunucu adı `otel`, ikinci ad `otel-rezervasyon.pages.dev.`, TTL 300.
   Sıra önemli: önce Pages'te alan adı eklenir, sonra CNAME. Metunic'teki diğer kayıtlara dokunulmaz.
4. Mac'teki `.env` içinde `FRONTEND_ORIGIN=https://otel.mehmetalparslan.com.tr` olmalı; yoksa backend CORS ile tarayıcı isteklerini reddeder. Değiştirince `docker compose --profile tunnel up -d backend`.
5. Kontrol: `https://otel.mehmetalparslan.com.tr` açılınca 4 otel listelenmeli; `/hotels/1` sayfası yenilendiğinde 404 değil otel sayfası gelmeli.
   Pages, projede `404.html` olmadığında her bilinmeyen yolu `index.html`'e verir (tek sayfalı uygulama davranışı); bu yüzden `_redirects` dosyası gerekmez. Eski `/* /index.html 200` kuralını Pages "sonsuz döngü" diye reddettiği için 17 Aralık'ta kaldırıldı.

`VITE_API_URL` derleme anında JS'ye gömülür ve herkese görünür; buraya gizli bilgi yazılmaz.

## Günlük işletim

| İş | Komut |
| --- | --- |
| Loglar | `docker compose logs -f backend` |
| Yeni kodu yayınla | `git pull && docker compose --profile tunnel up -d --build backend`; frontend için `bash scripts/pages-deploy.sh` |
| Yeni migration | `python3 scripts/migrate.py migrate` (3. adımdaki `export`'larla) |
| Durdur | `docker compose --profile tunnel down` (veri `mssql-data` volume'unda kalır) |
| Yedek | `python3 scripts/migrate.py backup` (3. adımdaki `export`'larla). Dosya adı çıktıda yazar; Mac'e almak için `docker cp otel-sql:/var/opt/mssql/data/<dosya>.bak ~/Desktop/` |
| Yedekten dönüş | `RESTORE DATABASE AnadoluHotels FROM DISK = N'/var/opt/mssql/data/<dosya>.bak' WITH REPLACE` (backend durdurulmuşken) |

`docker compose down -v` volume'ları da siler ve **tüm veriyi yok eder**; kullanmayın.

## Canlıda uçtan uca kontrol

Canlı ortam ilk kez açıldığında ve her sunumdan önce aynı sırayla yapılır. Hepsi 10 dakika sürer.

1. **Sağlık:** `https://otel-api.kazem-yapi.workers.dev/api/v1/health` -> `{"status":"UP"}`. Cloudflare panelinde tunnel "Healthy".
2. **Yedek:** `python3 scripts/migrate.py backup`. Sunumda bir şey bozulursa bu yedeğe dönülür.
3. **Postman (otomatik):** Ortamın `baseUrl` değerini canlı adrese çevirip koleksiyonu çalıştırın:
   ```
   npx newman run postman/anadolu-hotels.postman_collection.json \
     -e postman/anadolu-hotels.postman_environment.json \
     --env-var "baseUrl=https://otel-api.kazem-yapi.workers.dev" --env-var "demoPassword=$DEMO_PASSWORD"
   ```
   Hepsi yeşil olmalı. Not: son istek demo verisindeki bir konaklamayı kapatır, 03 klasörü de birkaç blokaj bırakır (30 dk sonra kendiliğinden düşer).
4. **Ekranlar (elle):** `https://otel.mehmetalparslan.com.tr` üzerinden:
   - Misafir: arama -> rezervasyon -> sayaç -> bölünmüş ödeme -> "Rezervasyonlarım"da CONFIRMED.
   - Resepsiyon (İstanbul): "Bugün" listesi -> check-in -> ek hizmet -> check-out -> oda panosunda CLEANING -> temizlik işini bitir -> AVAILABLE.
   - Yönetici: raporlar ve grafikler, katalogda bir fiyat değişikliği, işlem geçmişinde az önceki ödemenin kaydı.
5. **E-posta (açıksa):** Misafirin ödemesinden en geç 1–2 dakika sonra onay e-postası gelmeli. Gelmezse `docker compose logs backend | grep -i e-posta`.
6. **Tarayıcı konsolu:** F12 > Console'da kırmızı hata olmamalı (özellikle CORS: `FRONTEND_ORIGIN` canlı adres olmalı).

## Sunum günü kontrol listesi

- Mac uyku modunda olmamalı (Ayarlar > Pil > "Ekran kapalıyken otomatik uykuyu engelle") ve şarja takılı olmalı.
- Yukarıdaki "Canlıda uçtan uca kontrol" sunumdan en az bir saat önce yapılmış olmalı.
- Cloudflare panelinde tunnel "Healthy" mi?
- Yedek planı: canlı erişim koparsa aynı Mac'te `http://localhost:5173` (frontend `npm run dev`) ve `http://localhost:8080` ile gösterilir.

## Otomatik deploy (self-hosted runner)

`main`'e her merge'den sonra, CI yeşilse `.github/workflows/deploy.yml` Mac'te kodu günceller, yeni migration'ları uygular, backend'i yeniden derler ve `/api/v1/health` cevabını bekler.

1. Sunucu klasörü: Yukarıdaki adımları yaptığınız klon (ör. `~/otel`) kalıcı klasördür; `.env` orada durur. Başka bir yerdeyse depo değişkeni `DEPLOY_DIR` ile yolunu verin.
2. Runner kurulumu: GitHub > depo > Settings > Actions > Runners > New self-hosted runner > macOS. Sayfadaki komutları Mac'te çalıştırın (indir, `./config.sh`, sonra `./svc.sh install` ve `./svc.sh start` ile arka plan servisi). Etiketler `self-hosted, macOS` olmalı.
3. Açma: Settings > Secrets and variables > Actions > Variables > `DEPLOY_ENABLED` = `true`.
4. Deneme: Actions > Deploy > Run workflow. Yeşil biterse `https://otel-api.kazem-yapi.workers.dev/api/v1/health` cevap verir.

Runner kapalıyken (Mac uykuda) deploy işi kuyrukta bekler; Mac açılınca çalışır. `DEPLOY_ENABLED` açılmadıkça iş hiç başlamaz.
