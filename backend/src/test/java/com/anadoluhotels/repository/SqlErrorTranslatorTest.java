package com.anadoluhotels.repository;

import static org.assertj.core.api.Assertions.assertThat;

import java.sql.SQLException;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.UncategorizedSQLException;

import com.anadoluhotels.common.DomainException;

/**
 * SqlErrorTranslator birim testi.
 *
 * NE TEST EDER: Procedure'lerin THROW numaraları (510xx) Spring'in DataAccessException sarmalı
 * içinden bile bulunup sözleşmedeki HTTP koduna çevriliyor mu; bizim Türkçe mesajımız korunuyor
 * mu; sistem hatalarında (UNIQUE ihlali) SQL ayrıntısı DIŞARI SIZMIYOR mu; tanınmayan hata
 * olduğu gibi bırakılıyor mu (GlobalExceptionHandler 500 yapar).
 * NASIL? new SQLException(mesaj, sqlState, errorCode): SQL Server sürücüsünün getErrorCode()'u
 * THROW numarasını döndürür; testte aynısını elle kuruyoruz (veritabanı gerekmez).
 * BAĞLANTILAR: SqlErrorTranslator, V005–V009 THROW kodları.
 */
class SqlErrorTranslatorTest {

    private final SqlErrorTranslator translator = new SqlErrorTranslator();

    private static RuntimeException wrapped(int code, String message) {
        // JdbcTemplate'in fırlattığı biçim: UncategorizedSQLException(cause = SQLException)
        return new UncategorizedSQLException("EXEC dbo.usp_x", "EXEC dbo.usp_x", new SQLException(message, "S0001", code));
    }

    private DomainException translate(int code, String message) {
        RuntimeException result = translator.translate(wrapped(code, message));
        assertThat(result).isInstanceOf(DomainException.class);
        return (DomainException) result;
    }

    @Test
    void businessErrorsKeepTurkishMessage() {
        DomainException conflict = translate(51001, "Seçilen tarihler için uygun oda kalmadı.");
        assertThat(conflict.getStatus()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(conflict.getCode()).isEqualTo("ROOM_UNAVAILABLE");
        assertThat(conflict.getMessage()).isEqualTo("Seçilen tarihler için uygun oda kalmadı.");

        assertThat(translate(51002, "x").getStatus()).isEqualTo(HttpStatus.GONE);
        assertThat(translate(51003, "x").getCode()).isEqualTo("INVALID_STATUS");
        assertThat(translate(51004, "x").getCode()).isEqualTo("PAYMENT_AMOUNT_MISMATCH");
        assertThat(translate(51005, "x").getCode()).isEqualTo("CAPACITY_EXCEEDED");
        assertThat(translate(51007, "x").getStatus()).isEqualTo(HttpStatus.FORBIDDEN);
        assertThat(translate(51010, "x").getStatus()).isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    void uniqueViolationDoesNotLeakSql() {
        DomainException dup = translate(2627, "Violation of UNIQUE KEY constraint 'UQ_users_email'. Cannot insert duplicate key in object 'dbo.users'.");
        assertThat(dup.getCode()).isEqualTo("DUPLICATE");
        assertThat(dup.getMessage()).doesNotContain("dbo.users").doesNotContain("UQ_users_email");
    }

    @Test
    void deadlockIsRetryableConflict() {
        assertThat(translate(1205, "deadlock victim").getCode()).isEqualTo("CONCURRENCY_CONFLICT");
    }

    @Test
    void unknownErrorIsLeftAlone() {
        RuntimeException original = wrapped(208, "Invalid object name 'dbo.yok'.");
        assertThat(translator.translate(original)).isSameAs(original);
    }
}
