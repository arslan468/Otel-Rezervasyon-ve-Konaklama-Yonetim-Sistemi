package com.anadoluhotels.repository;

import java.sql.Date;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.List;

import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.dto.CatalogDtos;
import com.anadoluhotels.dto.ReportDtos.MonthlyReportResponse;
import com.anadoluhotels.dto.ReportDtos.PeriodReportResponse;
import com.anadoluhotels.dto.ReportDtos.ReportSummary;
import com.anadoluhotels.dto.ReportDtos.RoomTypeCollection;
import com.anadoluhotels.dto.ReportDtos.TopService;

/**
 * Yönetici raporlarının veritabanı çağrıları.
 *
 * NE YAPAR:
 *   - period  : V009 dbo.usp_report_period(@ActorUserId, @HotelId, @FromDate, @ToDate).
 *               Procedure 3 sonuç kümesi döndürür: (1) özet, (2) oda tipine göre tahsilat,
 *               (3) en çok kullanılan hizmetler. ProcedureExecutor.queryProcedureSets üçünü sırayla okur.
 *   - monthly : V009 dbo.usp_report_monthly(@ActorUserId, @HotelId, @Year) -> 12 satır (ay ay özet).
 *
 * YETKİ ve DOĞRULAMA procedure'lerde: yönetici değilse 51007 (403), tarih aralığı ters ya da
 * 366 günden uzunsa veya otel yoksa 51010 (400). Java aynı kuralları tekrar yazmaz.
 * NEDEN raporu SQL'de hesaplıyoruz? Milyonlarca satırı Java'ya taşıyıp toplamak yerine veritabanı
 * indeksli sorguyla toplar ve yalnızca sonucu gönderir (V010 indeksleri bu sorgular için).
 *
 * BAĞLANTILAR: ReportService, ProcedureExecutor, V009, V010, database/tests/11_reports_views.sql.
 */
@Repository
public class ReportRepository {

    private final ProcedureExecutor procedures;

    public ReportRepository(ProcedureExecutor procedures) {
        this.procedures = procedures;
    }

    @SuppressWarnings("unchecked")   // queryProcedureSets List<?> döndürür; tipleri mappers sırası garanti eder
    public PeriodReportResponse period(int actorUserId, Integer hotelId, LocalDate from, LocalDate to) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("HotelId", hotelId);          // null -> tüm oteller (procedure'de @HotelId IS NULL dalı)
        p.put("FromDate", Date.valueOf(from));
        p.put("ToDate", Date.valueOf(to));
        RowMapper<RoomTypeCollection> roomTypes = (rs, i) -> new RoomTypeCollection(rs.getInt("hotel_id"),
                rs.getInt("room_type_id"), rs.getString("room_type_code"), rs.getString("room_type_name"),
                CatalogDtos.money(rs.getBigDecimal("net_collection")));
        RowMapper<TopService> services = (rs, i) -> new TopService(rs.getInt("hotel_id"), rs.getString("service_code"),
                rs.getString("service_name"), rs.getLong("total_quantity"),
                CatalogDtos.money(rs.getBigDecimal("total_amount")));
        List<List<?>> sets = procedures.queryProcedureSets(actorUserId, "dbo.usp_report_period", p,
                List.of(ReportRepository::summary, roomTypes, services));
        ReportSummary summary = ((List<ReportSummary>) sets.get(0)).stream().findFirst()
                .orElseThrow(() -> new IllegalStateException("usp_report_period özet döndürmedi"));
        return new PeriodReportResponse(hotelId, from, to, summary,
                (List<RoomTypeCollection>) sets.get(1), (List<TopService>) sets.get(2));
    }

    public List<MonthlyReportResponse> monthly(int actorUserId, Integer hotelId, int year) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("HotelId", hotelId);
        p.put("Year", year);
        return procedures.queryProcedure(actorUserId, "dbo.usp_report_monthly", p,
                (rs, i) -> new MonthlyReportResponse(hotelId, year, rs.getInt("month_no"), summary(rs, i)));
    }

    /** fn_report_period sütunları -> ReportSummary. Hem dönem hem aylık raporda aynı eşleme. */
    static ReportSummary summary(ResultSet rs, int i) throws SQLException {
        return new ReportSummary(rs.getLong("capacity_room_nights"), rs.getLong("occupied_room_nights"),
                CatalogDtos.money(rs.getBigDecimal("occupancy_pct")),
                CatalogDtos.money(rs.getBigDecimal("net_collection")),
                CatalogDtos.money(rs.getBigDecimal("stay_revenue")),
                rs.getLong("cohort_count"), rs.getLong("cancelled_count"), rs.getLong("no_show_count"),
                CatalogDtos.money(rs.getBigDecimal("cancellation_pct")));
    }
}
