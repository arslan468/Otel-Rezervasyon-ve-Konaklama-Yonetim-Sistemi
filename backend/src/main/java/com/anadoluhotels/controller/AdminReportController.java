package com.anadoluhotels.controller;

import java.time.LocalDate;
import java.util.List;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.dto.ReportDtos.MonthlyReportResponse;
import com.anadoluhotels.dto.ReportDtos.PeriodReportResponse;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.ReportService;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;

/**
 * Yönetici rapor uçları (/api/v1/admin/** yalnızca ADMIN; SecurityConfig).
 *
 *   GET /api/v1/admin/reports/period?hotelId=&fromDate=&toDate= : dönem özeti + oda tipine göre
 *       tahsilat + en çok kullanılan hizmetler. toDate HARİÇ: [fromDate, toDate).
 *   GET /api/v1/admin/reports/monthly?hotelId=&year=            : yılın 12 ayı (grafik verisi).
 *
 * hotelId verilmezse dört otelin toplamı. @Min/@Max(year): V009 usp_report_monthly'nin kabul ettiği
 * 2025–2031 aralığı (takvim tablosu bu yılları kapsıyor).
 * Frontend yönetici panelinde grafikleri yalnızca bu sayılarla çizer, kendisi hesap yapmaz.
 * BAĞLANTILAR: ReportService, SecurityConfig, AdminReportControllerTest.
 */
@RestController
@RequestMapping("/api/v1/admin/reports")
public class AdminReportController {

    private final ReportService reports;
    private final CurrentUserService currentUser;

    public AdminReportController(ReportService reports, CurrentUserService currentUser) {
        this.reports = reports;
        this.currentUser = currentUser;
    }

    @GetMapping("/period")
    public PeriodReportResponse period(@RequestParam(required = false) Integer hotelId,
                                       @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fromDate,
                                       @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate toDate) {
        return reports.period(currentUser.require(), hotelId, fromDate, toDate);
    }

    @GetMapping("/monthly")
    public List<MonthlyReportResponse> monthly(@RequestParam(required = false) Integer hotelId,
                                               @RequestParam @Min(2025) @Max(2031) int year) {
        return reports.monthly(currentUser.require(), hotelId, year);
    }
}
