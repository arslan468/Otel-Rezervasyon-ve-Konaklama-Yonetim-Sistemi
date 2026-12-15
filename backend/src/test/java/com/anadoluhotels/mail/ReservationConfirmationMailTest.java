package com.anadoluhotels.mail;

import static org.assertj.core.api.Assertions.assertThat;

import java.math.BigDecimal;

import org.junit.jupiter.api.Test;

/**
 * ReservationConfirmationMail metin testi.
 *
 * NE TEST EDER: e-postada rezervasyon kodu, otel, Türkçe tarih (gg.aa.yyyy), gece/kişi sayısı,
 * Türkçe para biçimi (12.500,50) ve iptal kuralının bulunması. Para biçiminin sunucu diline
 * bağlı olmadığı (Locale tr-TR sabit) da doğrulanır.
 * BAĞLANTILAR: ReservationConfirmationMail, EmailOutboxJobTest.sample (örnek veri).
 */
class ReservationConfirmationMailTest {

    @Test
    void bodyContainsReservationDetails() {
        String body = ReservationConfirmationMail.body(EmailOutboxJobTest.sample(1, "ada@test.local", 0));

        assertThat(body)
                .contains("Sayın Ada Yılmaz")
                .contains("AH261220-00042")
                .contains("Anadolu Kapadokya")
                .contains("20.12.2026").contains("23.12.2026")
                .contains("3 gece, 2 kişi")
                .contains("7.500,00 TL")
                .contains("%50");
        assertThat(ReservationConfirmationMail.subject(EmailOutboxJobTest.sample(1, "x", 0)))
                .isEqualTo("Rezervasyonunuz onaylandı - AH261220-00042");
    }

    @Test
    void moneyUsesTurkishSeparators() {
        assertThat(ReservationConfirmationMail.money(new BigDecimal("12500.5"))).isEqualTo("12.500,50");
        assertThat(ReservationConfirmationMail.money(new BigDecimal("0"))).isEqualTo("0,00");
    }
}
