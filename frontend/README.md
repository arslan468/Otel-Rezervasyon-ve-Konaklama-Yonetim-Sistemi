# Frontend — Anadolu Hotels web arayüzü

React 19 + TypeScript (strict) + Vite + React Router. Düz CSS, ek arayüz kütüphanesi yok
(proje sözleşmesi 11.5). Veriler yalnızca gerçek backend API'sinden gelir; sahte veri yok.

## Çalıştırma

```bash
cd frontend
nvm use            # .nvmrc -> Node 24
npm ci             # package-lock.json'daki sürümlerle kur
npm run dev        # http://localhost:5173 (backend localhost:8080'de açık olmalı)
npm run build      # tsc -b (tip denetimi) + vite build -> dist/
```

Geliştirmede `VITE_API_URL` boş kalır; `vite.config.ts` içindeki proxy `/api` isteklerini
`localhost:8080`'e iletir. Canlıda Cloudflare Pages ortam değişkeni olarak backend'in tünel
adresi verilir (`.env.example`, `docs/deploy.md`).

## package.json neden yorumsuz?

JSON biçimi yorum satırını desteklemez; bu yüzden açıklaması burada:

| Alan | Ne işe yarar |
|---|---|
| `"type": "module"` | `.js`/`.ts` dosyaları ES modülü (`import`/`export`) sayılır. |
| `engines.node` | React Router 8 en az Node 22.22 ister; CI ve Mac'te Node 24 kullanılır. |
| `scripts.dev` | Vite geliştirme sunucusu (sıcak yenileme). |
| `scripts.build` | Önce `tsc -b` tüm tipleri denetler, hata varsa derleme durur; sonra `vite build`. CI'daki frontend işi bunu çalıştırır. |
| `scripts.typecheck` | Yalnız tip denetimi (derleme çıktısı üretmeden). |
| `scripts.preview` | `dist/` çıktısını yerelde canlıdaki gibi sunar. |
| `react`, `react-dom` | Arayüz kütüphanesi ve tarayıcıya çizen kısmı. |
| `react-router` | Adres → sayfa eşlemesi, korumalı rotalar (`src/router/AppRoutes.tsx`). |
| `recharts`, `react-is` | Yönetici raporlarındaki aylık grafikler (`src/pages/admin/MonthlyCharts.tsx`); `react-is` Recharts'ın React 19 ile çalışması için istediği yardımcı paket. Raporlar sayfası ayrı dosyaya bölünür (lazy), misafir bu kodu indirmez. |
| `typescript` | `~7.0.2`: yalnız yama sürümleri otomatik güncellenir; tip kuralları sürüm arasında değişebildiği için. |
| `vite`, `@vitejs/plugin-react` | Derleyici/paketleyici ve React (JSX, Fast Refresh) eklentisi. |
| `@types/*` | React ve Node için TypeScript tip tanımları (yalnız geliştirmede). |

`package-lock.json` npm tarafından üretilir, elle düzenlenmez; CI `npm ci` ile tam olarak
bu sürümleri kurar.

## Klasör yapısı

| Klasör | İçerik |
|---|---|
| `src/api/` | HTTP istemcisi (`client.ts`), backend DTO tipleri (`types.ts`), uç nokta fonksiyonları, `useApi` kancası, para/tarih biçimleme |
| `src/auth/` | Oturum (sessionStorage + `/auth/me`), `useAuth`, rol korumalı `RequireRole` |
| `src/components/` | Ortak bileşenler: Button, FormField, Money, StatusBadge, ErrorNotice, LoadingState, EmptyState |
| `src/layouts/` | Sayfa çerçeveleri (üst menü + alt bilgi) |
| `src/pages/` | Ekranlar; `public/` herkese açık sayfalar |
| `src/router/` | Rota tanımları |
| `src/styles/` | Tasarım belirteçleri, genel ve bileşen stilleri |
| `public/_redirects` | Cloudflare Pages SPA yönlendirmesi |
