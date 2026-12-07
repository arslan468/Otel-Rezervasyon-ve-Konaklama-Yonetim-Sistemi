package com.anadoluhotels.common;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;

class GlobalExceptionHandlerTest {

    private final Clock fixed = Clock.fixed(Instant.parse("2026-12-07T12:00:00Z"), ZoneOffset.UTC);
    private final GlobalExceptionHandler handler = new GlobalExceptionHandler(fixed);

    @Test
    void domainExceptionKeepsCodeAndStatus() {
        ResponseEntity<ApiError> response = handler.handleDomain(
                DomainException.conflict("ROOM_UNAVAILABLE", "Seçilen tarihler için uygun oda kalmadı."));

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(response.getBody()).isNotNull();
        assertThat(response.getBody().code()).isEqualTo("ROOM_UNAVAILABLE");
        assertThat(response.getBody().timestamp()).isEqualTo(Instant.parse("2026-12-07T12:00:00Z"));
    }

    @Test
    void unexpectedErrorHidesDetails() {
        ResponseEntity<ApiError> response = handler.handleUnexpected(
                new IllegalStateException("SELECT * FROM secret_table"));

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.INTERNAL_SERVER_ERROR);
        assertThat(response.getBody().message()).doesNotContain("secret_table");
        assertThat(response.getBody().traceId()).isNotBlank();
    }
}
