package com.anadoluhotels.common;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;

/**
 * GlobalExceptionHandler birim testi.
 *
 * NE TEST EDER: (1) İş kuralı hatası doğru HTTP durumu, kod ve zamanla dönüyor mu?
 * (2) Beklenmeyen hatada iç ayrıntı (SQL metni) kullanıcıya sızıyor mu? (sızmamalı)
 *
 * NEDEN Clock.fixed: ClockConfig sayesinde saat inject edilebiliyor; testte sabit saat verip
 * timestamp'in tam olarak beklenen değer olduğunu doğrulayabiliyoruz. Gerçek saat kullansaydık
 * test her çalıştırmada farklı değer görürdü.
 *
 * Spring bağlamı açılmaz; handler doğrudan "new" ile kurulur (saf Java birim testi, çok hızlı).
 */
class GlobalExceptionHandlerTest {

    // Testteki "şimdi" daima 2026-12-07 12:00 UTC.
    private final Clock fixed = Clock.fixed(Instant.parse("2026-12-07T12:00:00Z"), ZoneOffset.UTC);
    private final GlobalExceptionHandler handler = new GlobalExceptionHandler(fixed);

    @Test
    void domainExceptionKeepsCodeAndStatus() {
        // Oda dolu senaryosu: servis katmanının fırlatacağı 409 hatası.
        ResponseEntity<ApiError> response = handler.handleDomain(
                DomainException.conflict("ROOM_UNAVAILABLE", "Seçilen tarihler için uygun oda kalmadı."));

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);          // 409 korunmalı
        assertThat(response.getBody()).isNotNull();
        assertThat(response.getBody().code()).isEqualTo("ROOM_UNAVAILABLE");          // kod frontend'e aynen gitmeli
        assertThat(response.getBody().timestamp()).isEqualTo(Instant.parse("2026-12-07T12:00:00Z")); // sabit saat
    }

    @Test
    void unexpectedErrorHidesDetails() {
        // İçinde SQL metni olan beklenmeyen hata: güvenlik testi.
        ResponseEntity<ApiError> response = handler.handleUnexpected(
                new IllegalStateException("SELECT * FROM secret_table"));

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.INTERNAL_SERVER_ERROR);
        assertThat(response.getBody().message()).doesNotContain("secret_table");      // tablo adı sızmamalı
        assertThat(response.getBody().traceId()).isNotBlank();                       // log eşleştirme için traceId olmalı
    }

    @Test
    void unknownPathIs404NotInternalError() {
        // Yanlış yazılmış adres "beklenmeyen hata" (500) değil, 404 NOT_FOUND olmalı.
        ResponseEntity<ApiError> response = handler.handleNoResource(
                new org.springframework.web.servlet.resource.NoResourceFoundException(
                        org.springframework.http.HttpMethod.POST, "/api/v1/yok", "api/v1/yok"));

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(response.getBody().code()).isEqualTo("NOT_FOUND");
    }

    @Test
    void wrongMethodIs405() {
        ResponseEntity<ApiError> response = handler.handleMethodNotSupported(
                new org.springframework.web.HttpRequestMethodNotSupportedException("DELETE"));

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.METHOD_NOT_ALLOWED);
        assertThat(response.getBody().code()).isEqualTo("METHOD_NOT_ALLOWED");
    }
}
