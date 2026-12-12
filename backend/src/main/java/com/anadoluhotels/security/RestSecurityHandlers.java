package com.anadoluhotels.security;

import java.io.IOException;
import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.security.web.access.AccessDeniedHandler;
import org.springframework.stereotype.Component;

import com.anadoluhotels.common.ApiError;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import tools.jackson.databind.ObjectMapper;

/**
 * Güvenlik filtresinde oluşan 401/403 hatalarını da API'nin standart hata biçiminde (ApiError) yazar.
 *
 * NEDEN AYRI SINIF? Token geçersizse veya rol yetmiyorsa istek controller'a HİÇ ulaşmaz; bu yüzden
 * GlobalExceptionHandler (@RestControllerAdvice) bu hataları göremez. Spring Security'nin
 * kendi varsayılanı boş gövdeli 401 ve HTML/boş 403'tür; frontend tek bir hata biçimi beklediği
 * için (sözleşme bölüm 9.1) burada aynı JSON üretilir.
 *   - commence(...) : kimlik yok/geçersiz/süresi dolmuş -> 401 UNAUTHENTICATED
 *   - handle(...)   : kimlik var ama rol yetersiz (ör. GUEST -> /admin) -> 403 FORBIDDEN
 *
 * BAĞLANTILAR: SecurityConfig (exceptionHandling ve oauth2ResourceServer'a takılır), ApiError,
 * ClockConfig. ObjectMapper Spring Boot 4'ün Jackson 3 (tools.jackson) bean'idir.
 */
@Component
public class RestSecurityHandlers implements AuthenticationEntryPoint, AccessDeniedHandler {

    private final ObjectMapper objectMapper;
    private final Clock clock;

    public RestSecurityHandlers(ObjectMapper objectMapper, Clock clock) {
        this.objectMapper = objectMapper;
        this.clock = clock;
    }

    @Override
    public void commence(HttpServletRequest request, HttpServletResponse response,
                         AuthenticationException authException) throws IOException {
        write(response, HttpStatus.UNAUTHORIZED, "UNAUTHENTICATED", "Bu işlem için giriş yapmalısınız.");
    }

    @Override
    public void handle(HttpServletRequest request, HttpServletResponse response,
                       AccessDeniedException accessDeniedException) throws IOException {
        write(response, HttpStatus.FORBIDDEN, "FORBIDDEN", "Bu işlem için yetkiniz yok.");
    }

    private void write(HttpServletResponse response, HttpStatus status, String code, String message) throws IOException {
        ApiError body = new ApiError(Instant.now(clock), status.value(), code, message, List.of(),
                UUID.randomUUID().toString());
        response.setStatus(status.value());
        response.setContentType(MediaType.APPLICATION_JSON_VALUE);
        response.setCharacterEncoding("UTF-8");   // Türkçe karakterler bozulmasın
        objectMapper.writeValue(response.getOutputStream(), body);
    }
}
