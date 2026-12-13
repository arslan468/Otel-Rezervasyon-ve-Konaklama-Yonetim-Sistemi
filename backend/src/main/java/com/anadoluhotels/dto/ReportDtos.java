package com.anadoluhotels.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Yönetici rapor uçlarının yanıt kayıtları (docs/project-contract.md bölüm 9.3 ve 10).
 *
 * NE TAŞIR:
 *   - ReportSummary        : bir dönemin ölçümleri (doluluk, net tahsilat, konaklama geliri, iptal oranı).
 *                            V009 dbo.fn_report_period'un tek satırı.
 *   - RoomTypeCollection   : oda tipine göre net tahsilat (V009 fn_report_room_type_collection).
 *   - TopService           : en çok kullanılan ek hizmetler (V009 fn_report_top_services).
 *   - PeriodReportResponse : GET /admin/reports/period yanıtı (üç sonucun birleşimi).
 *   - MonthlyReportResponse: GET /admin/reports/monthly yanıt satırı (yılın 12 ayı).
 *
 * TANIMLAR (bölüm 10, sözlü sınavda sorulabilir):
 *   occupancyRatePercent = dolu oda-gece / kapasite oda-gece x 100 (payda 0 ise 0).
 *   netCollectedAmount   = dönemde alınan CHARGE − dönemde yapılan REFUND (paranın girdiği gün).
 *   stayRevenueAmount    = dönemde ÇIKIŞI yapılan konaklamaların toplam hesabı (oda + hizmet + geç çıkış).
 *   cancellationRatePercent = dönemde girişi planlanan (PENDING/EXPIRED hariç) rezervasyonlardan
 *                             iptal edilenlerin oranı; NO_SHOW iptal sayılmaz, ayrı sayılır.
 * Yüzde ve para alanları metin ("37.50", "1800.00"): frontend yalnızca gösterir, hesap yapmaz.
 *
 * BAĞLANTILAR: AdminReportController, ReportService, ReportRepository, V009, database/tests/11.
 */
public final class ReportDtos {

    private ReportDtos() {
    }

    public record ReportSummary(long capacityRoomNights, long occupiedRoomNights, String occupancyRatePercent,
                                String netCollectedAmount, String stayRevenueAmount, long reservationCount,
                                long cancellationCount, long noShowCount, String cancellationRatePercent) {
    }

    public record RoomTypeCollection(int hotelId, int roomTypeId, String roomTypeCode, String roomTypeName,
                                     String netCollectedAmount) {
    }

    /** serviceCode: hizmetin otel içindeki kodu (fn_report_top_services id değil kod döndürür). */
    public record TopService(int hotelId, String serviceCode, String serviceName, long quantity, String totalAmount) {
    }

    /** hotelId null: dört otelin toplamı. toDate hariçtir: [fromDate, toDate). */
    public record PeriodReportResponse(Integer hotelId, LocalDate fromDate, LocalDate toDate, ReportSummary summary,
                                       List<RoomTypeCollection> roomTypeRevenue, List<TopService> topServices) {
    }

    public record MonthlyReportResponse(Integer hotelId, int year, int month, ReportSummary summary) {
    }
}
