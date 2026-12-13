package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import com.anadoluhotels.repository.AuditRepository;
import com.anadoluhotels.repository.AuditRepository.AuditFilter;

/**
 * AuditService testi (WHERE metni: AuditRepositoryTest).
 *
 * NE TEST EDER:
 *   - Yerel gün -> UTC: 13 Aralık (İstanbul) = 12 Aralık 21:00Z; bitiş günü dahil (ertesi gün 00:00 yerel).
 *   - Biçimsiz tablo adı ve 100'den büyük sayfa 400.
 * BAĞLANTILAR: AuditService, AuditRepository.
 */
class AuditServiceTest {

    private final AuditRepository repo = mock(AuditRepository.class);
    private final AuditService service = new AuditService(repo);

    @Test
    void localDaysBecomeUtcBounds() {
        when(repo.search(org.mockito.ArgumentMatchers.any(), anyInt(), anyInt())).thenReturn(List.of());
        service.search("reservations", 101, null, LocalDate.of(2026, 12, 13), LocalDate.of(2026, 12, 13), 0, 50);
        ArgumentCaptor<AuditFilter> f = ArgumentCaptor.forClass(AuditFilter.class);
        verify(repo).search(f.capture(), eq(0), eq(50));
        assertThat(f.getValue().from()).isEqualTo(Instant.parse("2026-12-12T21:00:00Z"));
        assertThat(f.getValue().to()).isEqualTo(Instant.parse("2026-12-13T21:00:00Z"));
    }

    @Test
    void invalidInputIs400() {
        assertThatThrownBy(() -> service.search("reservations; DROP", null, null, null, null, 0, 50))
                .extracting("code").isEqualTo("VALIDATION_ERROR");
        assertThatThrownBy(() -> service.search(null, null, null, null, null, 0, 500))
                .extracting("code").isEqualTo("VALIDATION_ERROR");
    }
}
