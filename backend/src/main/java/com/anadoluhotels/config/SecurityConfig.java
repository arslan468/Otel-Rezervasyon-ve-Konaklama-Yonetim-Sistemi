package com.anadoluhotels.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;

/**
 * Spring Security'nin başlangıç ayarı: "varsayılan olarak her şey kapalı".
 *
 * NE YAPAR: Gelen her HTTP isteği bu filtre zincirinden geçer. Şu an yalnızca
 * /api/v1/health (HealthController) ve Swagger yolları açık; diğer her yol denyAll ile 403 döner.
 *
 * NEDEN "deny by default": Yeni bir endpoint eklenip yetki kuralı unutulursa
 * yanlışlıkla herkese açık kalmasın diye. Her yeni yol bilinçli olarak açılmak zorunda.
 * 9. günde JWT filtresi, /api/v1/auth/** ve public katalog yolları ile
 * rol bazlı kurallar (GUEST / RECEPTION / ADMIN, bkz. DomainEnums.Role) eklenecek.
 *
 * BAĞLANTILAR: WebConfig'teki CORS kuralı .cors(...) satırı sayesinde devreye girer;
 * OpenApiConfig'in sayfası buradaki permitAll satırı sayesinde açılır.
 */
@Configuration
public class SecurityConfig {

    @Bean
    public SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http
                // CSRF koruması cookie tabanlı oturumlar içindir. Biz JWT'yi Authorization
                // başlığında taşıyacağımız için (tarayıcı otomatik göndermez) CSRF riski yok, kapatıldı.
                .csrf(csrf -> csrf.disable())
                // CORS kurallarını WebConfig.addCorsMappings'ten alır (frontend adresine izin).
                .cors(Customizer.withDefaults())
                // STATELESS: sunucu HTTP oturumu (JSESSIONID) tutmaz; her istek kendi token'ıyla gelir.
                // Böylece backend yatayda çoğaltılabilir ve Cloudflare Tunnel arkasında sorun çıkmaz.
                .sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .authorizeHttpRequests(auth -> auth
                        // Canlılık kontrolü: CI, Docker healthcheck ve Tunnel izleme için açık.
                        .requestMatchers("/api/v1/health").permitAll()
                        // Swagger belgesi ve arayüzü (OpenApiConfig).
                        .requestMatchers("/v3/api-docs/**", "/swagger-ui/**", "/swagger-ui.html").permitAll()
                        // Geri kalan her şey kapalı (yukarıdaki "deny by default" açıklaması).
                        .anyRequest().denyAll());
        return http.build();
    }
}
