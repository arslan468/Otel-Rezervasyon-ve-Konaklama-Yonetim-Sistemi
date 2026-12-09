package com.anadoluhotels.config;

import io.swagger.v3.oas.models.Components;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.security.SecurityRequirement;
import io.swagger.v3.oas.models.security.SecurityScheme;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Swagger UI (API dokümantasyon sayfası) ayarı.
 *
 * NE YAPAR: springdoc kütüphanesi controller'ları tarayıp OpenAPI belgesi üretir;
 * bu sınıf o belgenin başlığını, sürümünü ve JWT güvenlik şemasını tanımlar.
 * Sayfa: http://localhost:8080/swagger-ui.html (yol application.yml'deki springdoc ayarından gelir).
 *
 * NEDEN: Sunumda ve frontend geliştirirken endpoint'leri elle denemek için.
 * "BearerAuth" şeması sayesinde Swagger'da "Authorize" butonuna JWT yapıştırılıp
 * korumalı endpoint'ler çağrılabilecek (JWT girişi 9. günde gelecek).
 *
 * BAĞLANTILAR: SecurityConfig, /v3/api-docs/** ve /swagger-ui/** yollarını herkese açık bırakır;
 * yoksa bu sayfa 403 verirdi.
 */
@Configuration
public class OpenApiConfig {

    // Şemanın adı; hem tanımda hem güvenlik gereksiniminde aynı isim kullanılmalı,
    // bu yüzden sabit (public static final) olarak tutuldu, yazım hatası riski kalmaz.
    public static final String BEARER_AUTH = "BearerAuth";

    // @Bean: dönen OpenAPI nesnesini Spring'e kaydeder; springdoc bunu bulup belgeye uygular.
    @Bean
    public OpenAPI anadoluHotelsOpenApi() {
        return new OpenAPI()
                // Swagger sayfasının üstünde görünen başlık/sürüm/açıklama.
                .info(new Info()
                        .title("Anadolu Hotels API")
                        .version("v1")
                        .description("Otel Rezervasyon ve Konaklama Yönetim Sistemi REST API"))
                // HTTP "Authorization: Bearer <token>" başlığıyla gönderilen JWT şeması.
                .components(new Components().addSecuritySchemes(BEARER_AUTH, new SecurityScheme()
                        .type(SecurityScheme.Type.HTTP)
                        .scheme("bearer")
                        .bearerFormat("JWT")))
                // Varsayılan olarak tüm endpoint'lerin bu şemayı istediğini belirtir
                // (health gibi açık uçlar da çalışır; token yoksa sadece gönderilmez).
                .addSecurityItem(new SecurityRequirement().addList(BEARER_AUTH));
    }
}
