// =============================================================================
// main.tsx — tarayıcıdaki giriş noktası
// -----------------------------------------------------------------------------
// index.html'deki <div id="root"> kabını bulur ve React uygulamasını içine çizer.
// StrictMode: geliştirmede effect'leri bilerek iki kez çalıştırır; temizlik fonksiyonu
// unutulmuş istek/zamanlayıcı hatalarını erkenden görünür kılar (useApi'deki abort gibi).
// Üretim derlemesinde ek maliyeti yoktur.
// Stiller burada bir kez içe aktarılır; Vite onları tek CSS dosyasında birleştirir.
// =============================================================================
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { App } from './App'
import './styles/global.css'
import './styles/components.css'
import './styles/pages.css'
import './styles/app.css'

const rootElement = document.getElementById('root')
// Kap yoksa (index.html bozulmuşsa) sessizce boş sayfa yerine açık hata verilir.
if (!rootElement) throw new Error('index.html içinde #root bulunamadı')

createRoot(rootElement).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
