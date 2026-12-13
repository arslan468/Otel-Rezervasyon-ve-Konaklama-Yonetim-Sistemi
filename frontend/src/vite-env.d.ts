// =============================================================================
// vite-env.d.ts — Vite ortam değişkenlerinin tip tanımı
// -----------------------------------------------------------------------------
// import.meta.env.VITE_API_URL'nin tipini TypeScript'e bildirir; yanlış adla
// (ör. VITE_APIURL) okunursa derleme hatası olur. Değer .env.example'da açıklanır,
// api/client.ts'de kullanılır.
// =============================================================================
interface ImportMetaEnv {
  readonly VITE_API_URL?: string
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}
