package com.anadoluhotels.repository;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;

import org.junit.jupiter.api.Test;

import com.anadoluhotels.repository.AuditRepository.AuditFilter;

/**
 * AuditRepository.where testi: WHERE yalnızca verilen filtreleri içerir; zaman değerleri JVM saat
 * diliminden bağımsız olarak UTC duvar saatiyle (datetime2) bağlanır.
 * BAĞLANTILAR: AuditRepository, AuditService.
 */
class AuditRepositoryTest {

    @Test
    void whereContainsOnlyGivenFilters() {
        List<Object> args = new ArrayList<>();
        assertThat(AuditRepository.where(new AuditFilter(null, null, null, null, null), args)).isEqualTo("WHERE 1 = 1 ");
        assertThat(args).isEmpty();

        String w = AuditRepository.where(new AuditFilter("payments", null, 7, Instant.parse("2026-12-12T21:00:00Z"), null), args);
        assertThat(w).contains("a.table_name = ?").contains("a.actor_user_id = ?").contains("a.occurred_at >= ?")
                .doesNotContain("record_id").doesNotContain("occurred_at <");
        assertThat(args.get(2).toString()).startsWith("2026-12-12 21:00:00");
    }
}
