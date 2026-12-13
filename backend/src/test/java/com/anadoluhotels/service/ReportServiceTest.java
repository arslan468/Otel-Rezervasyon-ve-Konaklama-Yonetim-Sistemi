package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.LocalDate;
import java.util.List;

import org.junit.jupiter.api.Test;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.dto.ReportDtos.PeriodReportResponse;
import com.anadoluhotels.dto.ReportDtos.ReportSummary;
import com.anadoluhotels.repository.ReportRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * ReportService birim testi.
 *
 * NE TEST EDER:
 *   - Ters veya boş aralık ve 366 günden uzun aralık procedure'e gitmeden 400 INVALID_DATE_RANGE.
 *   - Tam 366 gün (artık yıl) kabul edilir; hotelId null (tüm oteller) olduğu gibi iletilir.
 * BAĞLANTILAR: ReportService, ReportRepository, V009 usp_report_period (aynı sınırlar).
 */
class ReportServiceTest {

    private final ReportRepository repo = mock(ReportRepository.class);
    private final ReportService service = new ReportService(repo);
    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");

    @Test
    void invalidRangesNeverReachDatabase() {
        LocalDate d = LocalDate.of(2027, 3, 1);
        assertThatThrownBy(() -> service.period(admin, null, d, d)).extracting("code").isEqualTo("INVALID_DATE_RANGE");
        assertThatThrownBy(() -> service.period(admin, null, d, d.minusDays(1))).extracting("code").isEqualTo("INVALID_DATE_RANGE");
        assertThatThrownBy(() -> service.period(admin, null, d, d.plusDays(367))).extracting("code").isEqualTo("INVALID_DATE_RANGE");
        verify(repo, never()).period(anyInt(), any(), any(), any());
    }

    @Test
    void fullLeapYearIsAccepted() {
        LocalDate from = LocalDate.of(2028, 1, 1);
        LocalDate to = LocalDate.of(2029, 1, 1);   // 2028 artık yıl: 366 gün
        PeriodReportResponse r = new PeriodReportResponse(null, from, to,
                new ReportSummary(1, 1, "100.00", "0.00", "0.00", 0, 0, 0, "0.00"), List.of(), List.of());
        when(repo.period(9, null, from, to)).thenReturn(r);
        assertThat(service.period(admin, null, from, to)).isSameAs(r);
    }
}
