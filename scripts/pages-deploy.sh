#!/usr/bin/env bash
# =============================================================================
# DOSYA : scripts/pages-deploy.sh
# AMAÇ  : Frontend'i derleyip Cloudflare Pages'teki "otel-rezervasyon" projesine yüklemek
#         (canlı adres: https://otel.mehmetalparslan.com.tr).
# NEDEN : Pages projesi GitHub'a bağlı değil, "doğrudan yükleme" (direct upload) ile
#         çalışıyor; böylece Cloudflare'e GitHub erişimi vermek gerekmedi. Frontend'de
#         değişiklik olunca bu betik Mac'te bir kez çalıştırılır.
# GEREK : Node 20+, `npx wrangler login` ile Cloudflare girişi (bir kez).
# KULLANIM: depo kökünde `bash scripts/pages-deploy.sh`
# =============================================================================
set -euo pipefail   # herhangi bir komut hata verirse dur; tanımsız değişkene izin verme

# Depo kökünü betiğin yerinden bul (betik hangi klasörden çağrılırsa çağrılsın çalışsın).
KOK="$(cd "$(dirname "$0")/.." && pwd)"

# Tarayıcıdaki React uygulamasının istek atacağı API adresi. Derleme anında JS'ye gömülür,
# herkese görünür; gizli bilgi değildir. Ayrıntı: docs/deploy.md, "API köprüsü".
export VITE_API_URL="${VITE_API_URL:-https://otel-api.kazem-yapi.workers.dev}"

# 1) Bağımlılıkları kilit dosyasına göre kur ve üretim derlemesini al (frontend/dist).
cd "$KOK/frontend"
npm ci
npm run build

# 2) Yüklenecek dosyaları depo dışındaki geçici bir klasöre kopyala. Wrangler, bulunduğu
#    klasörde package.json görürse projeyi "Workers"a çevirmek için dosyaları değiştirmeye
#    çalışıyor (autoconfig); geçici klasörde bu olmaz. Kaynak haritaları (.map) yüklenmez.
GECICI="$(mktemp -d)"
trap 'rm -rf "$GECICI"' EXIT          # betik bitince geçici klasörü sil
cp -R dist "$GECICI/dist"
find "$GECICI/dist" -name '*.map' -delete

# 3) Pages'e yükle. --branch main = üretim (production) dağıtımı; özel alan adı buna bağlı.
cd "$GECICI"
npx wrangler pages deploy dist --project-name otel-rezervasyon --branch main --commit-dirty=true
