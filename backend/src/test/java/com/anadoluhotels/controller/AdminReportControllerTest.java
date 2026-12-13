package com.anadoluhotels.controller;

import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.dto.ReportDtos.MonthlyReportResponse;
import com.anadoluhotels.dto.ReportDtos.PeriodReportResponse;
import com.anadoluhotels.dto.ReportDtos.ReportSummary;
import com.anadoluhotels.dto.ReportDtos.RoomTypeCollection;
import com.anadoluhotels.dto.ReportDtos.TopService;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;
import com.anadoluhotels.security.UserAccount;
import com.anadoluhotels.service.ReportService;

/**
 * AdminReportController web katmanı testi (gerçek JWT, veritabanı yok).
 *
 * NE TEST EDER:
 *   - Resepsiyon token'ı raporlara 403 (yalnız ADMIN).
 *   - Dönem raporu JSON biçimi: özet yüzde/para metin, oda tipi ve hizmet listeleri.
 *   - Aylık rapor: yıl 2024 (aralık dışı) 400; geçerli yılda 12 satır biçimi.
 *   - fromDate eksikse 400.
 * BAĞLANTILAR: AdminReportController, SecurityConfig (/admin/** ADMIN), GlobalExceptionHandler.
 */
@WebMvcTest(controllers = AdminReportController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class AdminReportControllerTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JwtTokenService tokens;

    @MockitoBean
    private ReportService reports;

    @MockitoBean
    private CurrentUserService currentUser;

    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");
    private final UserAccount staff = new UserAccount(7, "r@test.local", "h", Role.RECEPTION, true, null, 3, 1, "Resepsiyon");
    private final ReportSummary summary = new ReportSummary(28, 7, "25.00", "1800.00", "1300.00", 2, 1, 0, "50.00");

    private String bearer(UserAccount u) {
        return "Bearer " + tokens.issue(u).value();
    }

    @Test
    void receptionCannotSeeReports() throws Exception {
        mvc.perform(get("/api/v1/admin/reports/period").param("fromDate", "2027-02-01").param("toDate", "2027-03-01")
                        .header("Authorization", bearer(staff)))
                .andExpect(status().isForbidden());
    }

    @Test
    void periodReportShape() throws Exception {
        LocalDate from = LocalDate.of(2027, 2, 1);
        LocalDate to = LocalDate.of(2027, 3, 1);
        when(currentUser.require()).thenReturn(admin);
        when(reports.period(eq(admin), isNull(), eq(from), eq(to))).thenReturn(new PeriodReportResponse(null, from, to,
                summary, List.of(new RoomTypeCollection(1, 2, "STD", "Standart", "1800.00")),
                List.of(new TopService(1, "SPA", "Spa", 3, "900.00"))));
        mvc.perform(get("/api/v1/admin/reports/period").param("fromDate", "2027-02-01").param("toDate", "2027-03-01")
                        .header("Authorization", bearer(admin)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.summary.occupancyRatePercent").value("25.00"))
                .andExpect(jsonPath("$.summary.netCollectedAmount").value("1800.00"))
                .andExpect(jsonPath("$.roomTypeRevenue[0].roomTypeName").value("Standart"))
                .andExpect(jsonPath("$.topServices[0].quantity").value(3))
                .andExpect(jsonPath("$.fromDate").value("2027-02-01"));
    }

    @Test
    void monthlyValidatesYear() throws Exception {
        when(currentUser.require()).thenReturn(admin);
        mvc.perform(get("/api/v1/admin/reports/monthly").param("year", "2024").header("Authorization", bearer(admin)))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
        when(reports.monthly(admin, 1, 2027)).thenReturn(List.of(new MonthlyReportResponse(1, 2027, 3, summary)));
        mvc.perform(get("/api/v1/admin/reports/monthly").param("year", "2027").param("hotelId", "1")
                        .header("Authorization", bearer(admin)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].month").value(3))
                .andExpect(jsonPath("$[0].summary.cancellationRatePercent").value("50.00"));
        mvc.perform(get("/api/v1/admin/reports/period").param("toDate", "2027-03-01").header("Authorization", bearer(admin)))
                .andExpect(status().isBadRequest());
    }
}
