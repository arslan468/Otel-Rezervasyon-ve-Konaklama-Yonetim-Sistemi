// =============================================================================
// vite.config.ts — Vite geliştirme sunucusu ve üretim derlemesi ayarları
// -----------------------------------------------------------------------------
// NE YAPAR?
//   - "npm run dev"  : http://localhost:5173 adresinde sıcak yeniden yüklemeli sunucu açar.
//   - "npm run build": dist/ klasörüne Cloudflare Pages'e yüklenecek statik dosyaları üretir.
// BAĞLANTILAR:
//   - Port 5173, backend'in CORS ayarındaki FRONTEND_ORIGIN varsayılanıyla aynıdır
//     (backend/.../config/WebConfig.java, application.yml). Port değişirse CORS reddeder;
//     bu yüzden strictPort: true ile "port doluysa başka porta kayma" engellenir.
//   - proxy: geliştirmede VITE_API_URL boş bırakılırsa /api istekleri Vite tarafından
//     localhost:8080'deki Spring Boot'a iletilir (src/api/client.ts aynı kökenden istek atar).
// =============================================================================
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  // React eklentisi: JSX dönüşümü ve "Fast Refresh" (kaydedince durumu koruyarak yenileme).
  plugins: [react()],
  server: {
    port: 5173,
    strictPort: true,
    proxy: {
      // "/api/v1/hotels" gibi istekler http://localhost:8080/api/v1/hotels'e gider.
      // changeOrigin: Host başlığını hedefe göre yeniden yazar (backend kendi adını görür).
      '/api': { target: 'http://localhost:8080', changeOrigin: true },
    },
  },
  build: {
    // Hata ayıklamada derlenmiş koddan kaynak satırına dönebilmek için kaynak haritası üret.
    sourcemap: true,
  },
})
