package com.anadoluhotels.service;

import java.time.LocalDate;
import java.time.ZoneId;

import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.dto.AuditDtos.AuditLogResponse;
import com.anadoluhotels.repository.AuditRepository;
import com.anadoluhotels.repository.AuditRepository.AuditFilter;

/**
 * İşlem geçmişi araması (yalnızca ADMIN).
 *
 * NE YAPAR: Parametreleri doğrular ve otelin yerel günlerini (Europe/Istanbul) UTC'ye çevirir:
 *   fromDate = 2026-12-13 -> 2026-12-12T21:00:00Z, toDate dahil gün -> ertesi gün 00:00 yerel.
 * tableName yalnızca küçük harf/alt çizgi (ör. reservations, payments); biçimsiz değer 400.
 * Sayfa boyutu en fazla 100: JSON değerleri büyük olabilir, tek istekte binlerce satır çekilmesin.
 * BAĞLANTILAR: AdminAuditController, AuditRepository, AuditServiceTest.
 */
@Service
public class AuditService {

    static final int MAX_PAGE_SIZE = 100;
    static final ZoneId HOTEL_ZONE = ZoneId.of("Europe/Istanbul");

    private final AuditRepository audit;

    public AuditService(AuditRepository audit) {
        this.audit = audit;
    }

    public PageResponse<AuditLogResponse> search(String tableName, Integer recordId, Integer actorUserId,
                                                 LocalDate fromDate, LocalDate toDate, int page, int size) {
        if (page < 0 || size < 1 || size > MAX_PAGE_SIZE) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Sayfa 0 veya büyük, boyut 1.." + MAX_PAGE_SIZE + " olmalıdır.");
        }
        if (tableName != null && !tableName.matches("[a-z_]{1,50}")) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Tablo adı geçersiz.");
        }
        if (fromDate != null && toDate != null && toDate.isBefore(fromDate)) {
            throw DomainException.badRequest("INVALID_DATE_RANGE", "Bitiş tarihi başlangıçtan önce olamaz.");
        }
        AuditFilter f = new AuditFilter(tableName, recordId, actorUserId,
                fromDate == null ? null : fromDate.atStartOfDay(HOTEL_ZONE).toInstant(),
                toDate == null ? null : toDate.plusDays(1).atStartOfDay(HOTEL_ZONE).toInstant());
        return new PageResponse<>(audit.search(f, page, size), page, size, audit.count(f));
    }
}
