# Canlıya alma: Alp'in Mac'i + Docker + Cloudflare Tunnel

Bu rehber, backend ile SQL Server'ı Alp'in Mac'inde Docker'da çalıştırıp `api.otel.<alan-adı>` adresiyle internete açmayı anlatıyor. Frontend Cloudflare Pages'te `otel.<alan-adı>` adresinde yayınlanır (7. adım).

```
Tarayıcı ──HTTPS──> Cloudflare ──(Tunnel)──> cloudflared ──> backend:8080 ──> sqlserver:1433
                                              (hepsi Alp'in Mac'inde, docker compose)
```

**Neden bu yapı?** Cloudflare SQL Server barındırmıyor (karar: 7 Aralık, `docs/decisions.md`). Tunnel, Mac'ten Cloudflare'e dışarı doğru bir bağlantı açtığı için modemde port açmak, sabit IP almak ya da SSL sertifikası kurmak gerekmiyor. Veritabanı portu yalnızca Mac'in kendisine açık (`127.0.0.1:1433`), yani dışarıdan erişilemiyor.

## Gerekenler

- Docker Desktop (Mac, Apple Silicon)
- Cloudflare hesabı ve alan adı (alan adının DNS'i Cloudflare'de olmalı)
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
| `FRONTEND_ORIGIN` | CORS'a izin verilen adres | `https://otel.<alan-adı>` |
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

1. Cloudflare panelinde **Zero Trust > Networks > Tunnels > Create a tunnel > Cloudflared** seçin, ad: `otel-mac`.
2. Kurulum ekranındaki token'ı (`eyJ...` ile başlayan uzun metin) `.env` içindeki `CLOUDFLARE_TUNNEL_TOKEN`'a yapıştırın. Kurulum komutunu çalıştırmayın; cloudflared zaten compose'da.
3. **Public Hostname** ekleyin: Subdomain `api.otel`, Domain `<alan-adı>`, Service `HTTP` → `backend:8080`.
   `backend`, compose ağındaki servis adıdır; cloudflared aynı ağda olduğu için bu adla ulaşır.

## 6. Her şeyi başlat

```
docker compose --profile tunnel up -d --build
docker compose ps
curl http://localhost:8080/api/v1/health                 # {"status":"UP"}
curl https://api.otel.<alan-adı>/api/v1/health           # aynı yanıt, internetten
```

## 7. Frontend: Cloudflare Pages

Frontend statik dosyadır (`frontend/dist`), Mac'te çalışmaz; Cloudflare Pages GitHub'daki `main` dalından kendisi derler.

1. Cloudflare paneli > Workers & Pages > Create > Pages > **Connect to Git** > bu depo.
2. Derleme ayarları:

   | Ayar | Değer |
   | --- | --- |
   | Production branch | `main` |
   | Root directory | `frontend` |
   | Build command | `npm ci && npm run build` |
   | Build output directory | `dist` |
   | Ortam değişkeni `NODE_VERSION` | `24` |
   | Ortam değişkeni `VITE_API_URL` | `https://api.otel.<alan-adı>` (sonunda `/` yok) |

3. Custom domains > `otel.<alan-adı>` ekle (alan adı Cloudflare'de olduğu için DNS kaydını kendisi açar).
4. Mac'teki `.env` içinde `FRONTEND_ORIGIN=https://otel.<alan-adı>` olmalı; yoksa backend CORS ile tarayıcı isteklerini reddeder. Değiştirince `docker compose --profile tunnel up -d backend`.
5. Kontrol: `https://otel.<alan-adı>` açılınca 4 otel listelenmeli; `https://otel.<alan-adı>/hotels/1` sayfası yenilendiğinde 404 değil otel sayfası gelmeli (`frontend/public/_redirects`).

`VITE_API_URL` derleme anında JS'ye gömülür ve herkese görünür; buraya gizli bilgi yazılmaz.

## Günlük işletim

| İş | Komut |
| --- | --- |
| Loglar | `docker compose logs -f backend` |
| Yeni kodu yayınla | `git pull && docker compose --profile tunnel up -d --build backend` |
| Yeni migration | `python3 scripts/migrate.py migrate` (3. adımdaki `export`'larla) |
| Durdur | `docker compose --profile tunnel down` (veri `mssql-data` volume'unda kalır) |
| Yedek | `python3 scripts/migrate.py backup` (3. adımdaki `export`'larla). Dosya adı çıktıda yazar; Mac'e almak için `docker cp otel-sql:/var/opt/mssql/data/<dosya>.bak ~/Desktop/` |
| Yedekten dönüş | `RESTORE DATABASE AnadoluHotels FROM DISK = N'/var/opt/mssql/data/<dosya>.bak' WITH REPLACE` (backend durdurulmuşken) |

`docker compose down -v` volume'ları da siler ve **tüm veriyi yok eder**; kullanmayın.

## Canlıda uçtan uca kontrol

Canlı ortam ilk kez açıldığında ve her sunumdan önce aynı sırayla yapılır. Hepsi 10 dakika sürer.

1. **Sağlık:** `https://api.otel.<alan-adı>/api/v1/health` -> `{"status":"UP"}`. Cloudflare panelinde tunnel "Healthy".
2. **Yedek:** `python3 scripts/migrate.py backup`. Sunumda bir şey bozulursa bu yedeğe dönülür.
3. **Postman (otomatik):** Ortamın `baseUrl` değerini canlı adrese çevirip koleksiyonu çalıştırın:
   ```
   npx newman run postman/anadolu-hotels.postman_collection.json \
     -e postman/anadolu-hotels.postman_environment.json \
     --env-var "baseUrl=https://api.otel.<alan-adı>" --env-var "demoPassword=$DEMO_PASSWORD"
   ```
   Hepsi yeşil olmalı. Not: son istek demo verisindeki bir konaklamayı kapatır, 03 klasörü de birkaç blokaj bırakır (30 dk sonra kendiliğinden düşer).
4. **Ekranlar (elle):** `https://otel.<alan-adı>` üzerinden:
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
4. Deneme: Actions > Deploy > Run workflow. Yeşil biterse `https://api.otel.<alan-adı>/api/v1/health` cevap verir.

Runner kapalıyken (Mac uykuda) deploy işi kuyrukta bekler; Mac açılınca çalışır. `DEPLOY_ENABLED` açılmadıkça iş hiç başlamaz.
