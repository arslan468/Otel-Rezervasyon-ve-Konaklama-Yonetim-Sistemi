package com.anadoluhotels.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.method.configuration.EnableMethodSecurity;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationConverter;
import org.springframework.security.oauth2.server.resource.authentication.JwtGrantedAuthoritiesConverter;
import org.springframework.security.web.SecurityFilterChain;

import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;

/**
 * Spring Security ayarı: JWT ile kimlik doğrulama, rol bazlı yetki, "varsayılan olarak kapalı".
 *
 * NE YAPAR: Gelen her HTTP isteği bu filtre zincirinden geçer.
 *   1) Authorization: Bearer <token> başlığı varsa oauth2ResourceServer token'ı doğrular
 *      (JwtConfig.jwtDecoder: imza HS256, süre, yayıncı). Geçersizse 401 (RestSecurityHandlers).
 *   2) Token'daki "role" claim'i ROLE_GUEST / ROLE_RECEPTION / ROLE_ADMIN yetkisine çevrilir.
 *   3) Yol kuralları (yukarıdan aşağı İLK eşleşen kural uygulanır):
 *        health, Swagger, POST /auth/login, POST /auth/register  -> herkese açık
 *        GET /hotels, /hotels/**, /availability (katalog)         -> herkese açık (9. gün, Efe)
 *        /api/v1/admin/**                                        -> yalnızca ADMIN
 *        /api/v1/reception/**                                    -> RECEPTION veya ADMIN
 *        /api/v1/** (geri kalan API)                             -> giriş yapmış herkes
 *        diğer her şey                                           -> kapalı (denyAll)
 *   Rol yetiyor ama kayıt başkasınınsa (ör. misafir başka misafirin rezervasyonu) bunu yol kuralı
 *   değil servis + stored procedure (fn_actor_can_act) engeller: "kimlik doğrulama" (kimsin?) ile
 *   "yetkilendirme" (bunu yapabilir misin?) ayrı katmanlardır.
 *
 * NEDEN "deny by default": Yeni bir endpoint eklenip kural unutulursa yanlışlıkla herkese açık
 * kalmasın; her public yol bilinçli olarak açılmak zorunda.
 * NEDEN CSRF kapalı? CSRF cookie tabanlı oturumların açığıdır; JWT'yi Authorization başlığında
 * taşıyoruz (tarayıcı bunu başka siteden gelen istekte otomatik eklemez).
 *
 * BAĞLANTILAR: JwtConfig, JwtTokenService.ROLE_CLAIM, RestSecurityHandlers, WebConfig (CORS),
 * AuthController, SecurityRulesTest (kuralların testi).
 */
@Configuration
@EnableMethodSecurity   // ileride servislerde @PreAuthorize("hasRole('ADMIN')") kullanılabilsin
public class SecurityConfig {

    @Bean
    public SecurityFilterChain securityFilterChain(HttpSecurity http, RestSecurityHandlers handlers) throws Exception {
        http
                .csrf(csrf -> csrf.disable())
                // CORS kurallarını WebConfig.addCorsMappings'ten alır (frontend adresine izin).
                .cors(Customizer.withDefaults())
                // STATELESS: sunucu HTTP oturumu (JSESSIONID) tutmaz; her istek kendi token'ıyla gelir.
                .sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .authorizeHttpRequests(auth -> auth
                        // Canlılık kontrolü: CI, Docker healthcheck ve Tunnel izleme için açık.
                        .requestMatchers("/api/v1/health").permitAll()
                        // Swagger belgesi ve arayüzü (OpenApiConfig).
                        .requestMatchers("/v3/api-docs/**", "/swagger-ui/**", "/swagger-ui.html").permitAll()
                        // Giriş ve misafir kaydı: henüz token yok, açık olmak zorunda.
                        .requestMatchers(HttpMethod.POST, "/api/v1/auth/login", "/api/v1/auth/register").permitAll()
                        // Herkese açık katalog ve müsaitlik araması (yalnızca okuma, GET): misafir giriş
                        // yapmadan otelleri ve boş odaları görebilsin (CatalogController).
                        .requestMatchers(HttpMethod.GET, "/api/v1/hotels", "/api/v1/hotels/**", "/api/v1/availability").permitAll()
                        // Yönetici ve resepsiyon ekranlarının API'leri: rol kontrolü burada.
                        .requestMatchers("/api/v1/admin/**").hasRole("ADMIN")
                        .requestMatchers("/api/v1/reception/**").hasAnyRole("RECEPTION", "ADMIN")
                        // "Benim ..." uçları (GET /me/reservations): yalnızca misafir hesabı. Personelin
                        // kendi "rezervasyonları" yoktur; resepsiyon listesi /reception/reservations'da (11. gün).
                        // Kural URL düzeyinde: reddedilince RestSecurityHandlers aynı JSON 403'ü döner.
                        .requestMatchers("/api/v1/me/**").hasRole("GUEST")
                        // Geri kalan API: giriş yapmış her rol (sahiplik kontrolü servislerde).
                        .requestMatchers("/api/v1/**").authenticated()
                        // Geri kalan her şey kapalı.
                        .anyRequest().denyAll())
                // Bearer token doğrulama. Hatalı/süresi dolmuş token'da da JSON 401 dönsün.
                .oauth2ResourceServer(oauth -> oauth
                        .jwt(jwt -> jwt.jwtAuthenticationConverter(jwtAuthenticationConverter()))
                        .authenticationEntryPoint(handlers))
                // Token hiç yoksa (401) veya rol yetmiyorsa (403) aynı JSON biçimi.
                .exceptionHandling(ex -> ex
                        .authenticationEntryPoint(handlers)
                        .accessDeniedHandler(handlers));
        return http.build();
    }

    /**
     * "role": "ADMIN" claim'ini Spring'in yetki nesnesine (ROLE_ADMIN) çevirir.
     * hasRole("ADMIN") kontrolü "ROLE_" önekli yetkiye bakar; önek burada eklenir.
     */
    static JwtAuthenticationConverter jwtAuthenticationConverter() {
        JwtGrantedAuthoritiesConverter authorities = new JwtGrantedAuthoritiesConverter();
        authorities.setAuthoritiesClaimName(JwtTokenService.ROLE_CLAIM);
        authorities.setAuthorityPrefix("ROLE_");
        JwtAuthenticationConverter converter = new JwtAuthenticationConverter();
        converter.setJwtGrantedAuthoritiesConverter(authorities);
        return converter;
    }
}
