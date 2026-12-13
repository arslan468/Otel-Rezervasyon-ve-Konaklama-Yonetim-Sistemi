package com.anadoluhotels.service;

import java.time.LocalDate;
import java.util.List;

import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.ReportDtos.MonthlyReportResponse;
import com.anadoluhotels.dto.ReportDtos.PeriodReportResponse;
import com.anadoluhotels.repository.ReportRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * Yönetici raporları.
 *
 * NE YAPAR: Tarih aralığını erken kontrol eder (kullanıcıya hızlı, açık mesaj), sonra procedure'ü
 * çağırır. Procedure aynı kuralları tekrar kontrol eder (51010); asıl güvence oradadır.
 * NEDEN 366? Bir yıllık (artık yıl dahil) rapor yeterli; daha uzun aralık gereksiz yük getirir
 * (sözleşme bölüm 10).
 * Yetki: URL kuralı (/admin/** yalnız ADMIN, SecurityConfig) + procedure içi fn_is_report_admin.
 * BAĞLANTILAR: AdminReportController, ReportRepository, V009, ReportServiceTest.
 */
@Service
public class ReportService {

    static final int MAX_DAYS = 366;

    private final ReportRepository reports;

    public ReportService(ReportRepository reports) {
        this.reports = reports;
    }

    public PeriodReportResponse period(UserAccount actor, Integer hotelId, LocalDate from, LocalDate to) {
        if (!to.isAfter(from)) {
            throw DomainException.badRequest("INVALID_DATE_RANGE", "Başlangıç tarihi bitiş tarihinden önce olmalıdır.");
        }
        if (from.plusDays(MAX_DAYS).isBefore(to)) {
            throw DomainException.badRequest("INVALID_DATE_RANGE", "Rapor aralığı en fazla " + MAX_DAYS + " gün olabilir.");
        }
        return reports.period(actor.id(), hotelId, from, to);
    }

    public List<MonthlyReportResponse> monthly(UserAccount actor, Integer hotelId, int year) {
        return reports.monthly(actor.id(), hotelId, year);
    }
}
