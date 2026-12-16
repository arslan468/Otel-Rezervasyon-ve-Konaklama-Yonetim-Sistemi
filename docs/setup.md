# Kurulum: projeyi sıfırdan çalıştırma

Bu rehber, projeyi yeni bir bilgisayarda (macOS veya Linux; Windows'ta WSL) geliştirme için
ayağa kaldırır. Canlı ortam (Mac + Cloudflare Tunnel + Pages) ayrı anlatılır:
[docs/deploy.md](deploy.md).

Sonuçta üç parça çalışır:

| Parça | Adres | Nereden |
| --- | --- | --- |
| SQL Server 2022 | `localhost:1433` | Docker (`docker compose up -d sqlserver`) |
| Backend (Spring Boot) | `http://localhost:8080` (Swagger: `/swagger-ui.html`) | `./mvnw spring-boot:run` |
| Frontend (React) | `http://localhost:5173` | `npm run dev` |

## 1. Gerekenler

| Araç | Sürüm | Not |
| --- | --- | --- |
| Docker Desktop | güncel | Apple Silicon'da "Use Rosetta for x86/amd64 emulation" açık olmalı (deploy.md adım 1) |
| Java | 21 | Maven ayrıca kurulmaz; depodaki `./mvnw` indirir |
| Node.js | 24 | `frontend/.nvmrc`; `nvm use` ile |
| Python | 3.10+ | Yalnızca `scripts/migrate.py` için, ek paket gerekmez |
| Git | güncel | |

## 2. Depoyu al ve `.env` hazırla

```bash
git clone https://github.com/arslan468/Otel-Rezervasyon-ve-Konaklama-Yonetim-Sistemi.git otel
cd otel
cp .env.example .env
```

`.env`'de şu dört alanı doldurun. Değerleri kendiniz üretin, kimseyle paylaşmayın; `.env` git'e girmez.

| Değişken | Ne | Örnek üretim |
| --- | --- | --- |
| `MSSQL_SA_PASSWORD` | SQL Server yönetici şifresi | büyük/küçük harf + rakam + sembol, en az 8 karakter |
| `DB_PASSWORD` | Uygulama kullanıcısı `otel_app`'in şifresi | aynı kural |
| `JWT_SECRET_BASE64` | Token imza anahtarı | `openssl rand -base64 32` |
| `DEMO_PASSWORD` | Demo hesaplarının ortak parolası | en az 10 karakter |

## 3. Veritabanı

```bash
docker compose up -d sqlserver
docker compose ps                     # otel-sql "healthy" olana kadar bekleyin (~30 sn)

# migrate.py bağlantı bilgisini ortam değişkenlerinden okur (şifre komut satırına yazılmaz).
export MSSQL_PASSWORD="$(grep -E '^MSSQL_SA_PASSWORD=' .env | cut -d= -f2-)"
export DB_PASSWORD="$(grep -E '^DB_PASSWORD=' .env | cut -d= -f2-)"
export SQLCMD="docker exec -i -e SQLCMDPASSWORD otel-sql /opt/mssql-tools18/bin/sqlcmd"

python3 scripts/migrate.py all        # veritabanı + 10 migration + örnek veri + 14 SQL testi
python3 scripts/migrate.py app-user   # az yetkili uygulama kullanıcısı otel_app
```

`all` sonunda her test dosyası için `GEÇTİ` görmelisiniz. `SQLCMD` değişkeni, bilgisayara
sqlcmd kurmadan konteynerin içindekini kullanır.

Örnek veri: 4 otel, 80 oda, 200 misafir, yaklaşık 800 rezervasyon (bugüne göre geçmiş ve
gelecek), konaklamalar, ödemeler ve temizlik kayıtları.

## 4. Backend

```bash
cd backend
export DB_USER=otel_app
export DB_PASSWORD="$(grep -E '^DB_PASSWORD=' ../.env | cut -d= -f2-)"
export JWT_SECRET_BASE64="$(grep -E '^JWT_SECRET_BASE64=' ../.env | cut -d= -f2-)"
export DEMO_PASSWORD="$(grep -E '^DEMO_PASSWORD=' ../.env | cut -d= -f2-)"
SPRING_PROFILES_ACTIVE=demo ./mvnw spring-boot:run
```

`demo` profili ilk açılışta demo hesaplarını oluşturur. Hepsinin parolası `DEMO_PASSWORD`:

| Rol | E-posta |
| --- | --- |
| Misafir | `misafir@anadoluhotels.local` |
| Resepsiyon | `resepsiyon.ist@anadoluhotels.local` (ayrıca `.ank`, `.siv`, `.cnk`) |
| Yönetici | `yonetici@anadoluhotels.local` |

Kontrol: `curl http://localhost:8080/api/v1/health` -> `{"status":"UP"}`.

Neden `.env`'i `source` ile yüklemiyoruz? `DB_URL` değerindeki `;` karakterleri kabukta komut
ayırıcı sayılır ve hata verir. Yukarıdaki `grep | cut` yalnızca gereken satırı okur.

## 5. Frontend

```bash
cd frontend
nvm use
npm ci
npm run dev          # http://localhost:5173
```

Geliştirmede `VITE_API_URL` boş kalır. Vite, `/api` isteklerini `localhost:8080`'e iletir, bu
yüzden CORS ayarı gerekmez.

## 6. Testler

| Ne | Komut |
| --- | --- |
| Backend birim testleri | `cd backend && ./mvnw verify` |
| SQL testleri | `python3 scripts/migrate.py test` (3. adımdaki `export`'larla) |
| İndeks ölçümü | `python3 scripts/migrate.py benchmark` |
| Postman / newman | `postman/README.md` |
| Frontend tip denetimi | `cd frontend && npm run build` |

Ayrıntılı test raporu: [docs/test-report.md](test-report.md).

## Sık karşılaşılan sorunlar

| Belirti | Neden ve çözüm |
| --- | --- |
| `docker compose` "MSSQL_SA_PASSWORD .env dosyasında tanımlı olmalı" | `.env` eksik veya alan boş (2. adım) |
| SQL Server konteyneri hemen kapanıyor | Şifre karmaşıklık kuralını karşılamıyor; `docker compose logs sqlserver` |
| `migrate.py`: "MSSQL_PASSWORD ortam değişkeni tanımlı değil" | 3. adımdaki `export`'lar yeni terminalde tekrar yapılmalı |
| Backend açılırken "Login failed for user 'otel_app'" | `migrate.py app-user` çalıştırılmadı veya `DB_PASSWORD` farklı |
| Demo hesaplarıyla giriş 401 | Backend `demo` profiliyle ve `DEMO_PASSWORD` dolu olarak başlatılmadı |
| Tarayıcıda her şey "oturum süresi doldu" | Backend `JWT_SECRET_BASE64` olmadan açıldıysa her yeniden başlatmada anahtar değişir; `.env`'den verin |
