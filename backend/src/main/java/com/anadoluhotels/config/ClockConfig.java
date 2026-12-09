package com.anadoluhotels.config;

import java.time.Clock;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Uygulamanın tek saat kaynağı (java.time.Clock bean'i).
 *
 * NE YAPAR: Kodun her yerinde Instant.now() yerine Instant.now(clock) kullanılır;
 * clock buradan inject edilir.
 *
 * NEDEN: (1) Test edilebilirlik: testlerde Clock.fixed(...) verilerek zaman sabitlenir
 * (örnek: GlobalExceptionHandlerTest hata zamanını 2026-12-07T12:00Z olarak doğrular).
 * Süresi dolan rezervasyon (PENDING -> EXPIRED) gibi zamana bağlı kurallar da böyle test edilecek.
 * (2) UTC: Olay zamanları (created_at, audit_logs, payments) veritabanında DATETIME2 UTC
 * olarak tutulur (V001/V002 SYSUTCDATETIME()). Java tarafı da UTC kullanınca saat dilimi
 * kayması olmaz. Konaklama tarihleri ise DATE'tir (gece bazlı), saat dilimiyle ilgisi yoktur.
 *
 * BAĞLANTILAR: GlobalExceptionHandler bu bean'i constructor'dan alır; application.yml'de
 * jackson.time-zone ve hibernate.jdbc.time_zone de UTC'ye ayarlıdır.
 */
@Configuration
public class ClockConfig {

    // Sistem saatini UTC olarak veren gerçek saat; testlerde bunun yerine sabit saat verilir.
    @Bean
    public Clock clock() {
        return Clock.systemUTC();
    }
}
