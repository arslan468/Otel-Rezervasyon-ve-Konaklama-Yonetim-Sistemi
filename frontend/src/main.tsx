// =============================================================================
// main.tsx — tarayıcıdaki giriş noktası
// -----------------------------------------------------------------------------
// index.html'deki <div id="root"> kabını bulur ve React uygulamasını içine çizer.
// StrictMode: geliştirmede effect'leri bilerek iki kez çalıştırır; temizlik fonksiyonu
// unutulmuş istek/zamanlayıcı hatalarını erkenden görünür kılar (useApi'deki abort gibi).
// Üretim derlemesinde ek maliyeti yoktur.
// Stiller burada bir kez içe aktarılır; Vite onları tek CSS dosyasında birleştirir.
// Yazı tipleri (modern arayüz, 17 Ara): @fontsource paketleri yazı tipi dosyalarını npm'den
// getirir ve derlemeye KENDİ dosyamız olarak ekler; Google Fonts gibi dış sunucuya istek
// gitmez (gizlilik + çevrimdışı çalışma). İkisi de SIL Open Font License: ücretsiz, ticari
// kullanım serbest. Inter: gövde metni; Playfair Display: başlıklar (otel/lüks havası).
// "Variable" sürümler tek dosyada tüm kalınlıkları içerir; latin-ext alt kümesi Türkçe
// karakterleri (ğ, ş, İ, ı) kapsar.
// =============================================================================
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { App } from './App'
import '@fontsource-variable/inter'
import '@fontsource-variable/playfair-display'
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
