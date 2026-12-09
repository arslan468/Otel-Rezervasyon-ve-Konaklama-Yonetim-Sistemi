package com.anadoluhotels.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.CorsRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

/**
 * CORS (Cross-Origin Resource Sharing) ayarı.
 *
 * NE YAPAR: Tarayıcı, farklı adresteki bir sayfanın (React frontend) API'ye istek atmasını
 * varsayılan olarak engeller. Bu sınıf yalnızca FRONTEND_ORIGIN adresine izin verir.
 *
 * NEDEN TEK ADRES: "*" (herkese açık) verseydik başka sitelerin sayfaları da
 * kullanıcının tarayıcısından API'mizi çağırabilirdi. Yerelde http://localhost:5173 (Vite),
 * canlıda Cloudflare Pages'teki otel.<alan-adı> adresi verilecek.
 *
 * BAĞLANTILAR: Değer application.yml'deki app.frontend-origin'den, o da FRONTEND_ORIGIN
 * ortam değişkeninden gelir (.env.example). SecurityConfig'teki .cors(...) bu kuralları kullanır.
 */
@Configuration
public class WebConfig implements WebMvcConfigurer {

    private final String frontendOrigin;

    // @Value: application.yml'deki değeri constructor'a enjekte eder. Constructor injection
    // seçildi çünkü alan final olabiliyor ve sınıf testte elle de kurulabiliyor.
    public WebConfig(@Value("${app.frontend-origin}") String frontendOrigin) {
        this.frontendOrigin = frontendOrigin;
    }

    @Override
    public void addCorsMappings(CorsRegistry registry) {
        // Yalnızca /api/** yollarına uygulanır.
        registry.addMapping("/api/**")
                .allowedOrigins(frontendOrigin)
                // REST'te kullanacağımız metotlar; OPTIONS tarayıcının "preflight" isteği içindir.
                .allowedMethods("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS")
                // Authorization: JWT; Content-Type: JSON gövde;
                // Idempotency-Key: aynı ödeme/rezervasyon isteği iki kez gelirse tekrar işlenmesin diye
                // (V002'deki payment_operations UNIQUE kısıtıyla birlikte çalışacak).
                .allowedHeaders("Authorization", "Content-Type", "Idempotency-Key")
                // Tarayıcı preflight cevabını 1 saat önbellekte tutar, her istekte tekrar sormaz.
                .maxAge(3600);
    }
}
