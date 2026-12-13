package com.anadoluhotels.dto;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.anadoluhotels.dto.PaymentDtos.PaymentPart;
import com.fasterxml.jackson.annotation.JsonProperty;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

/**
 * Resepsiyon ekranlarının istek/yanıt kayıtları (docs/project-contract.md bölüm 9.3).
 *
 * NE TAŞIR:
 *   - EventResponse       : bugünün girişleri (ARRIVAL) ve çıkışları (DEPARTURE) listesi satırı.
 *   - RoomStatusResponse  : oda panosu satırı (boş/dolu/temizlikte/bakımda + açık temizlik işi).
 *   - StayResponse        : check-in sonucu (konaklama kaydı).
 *   - AddServiceRequest / StayServiceResponse / ReasonRequest : ek hizmet ekleme, iptal, no-show.
 *   - BillResponse        : konaklama hesabı (toplamlar + satır detayları).
 *   - CheckoutRequest / CheckoutResult : check-out (geç çıkış, kalan bakiye ödemesi).
 *   - ExtraServiceOption  : hizmet ekleme formundaki seçenekler.
 *
 * Para alanları yine "1250.00" metni (CatalogDtos.money), zamanlar UTC Instant ("...Z").
 * BAĞLANTILAR: ReceptionController, ReceptionService, ReceptionRepository; V007 (check-in, hizmet),
 * V008 (fn_stay_bill, usp_check_out), V006 (usp_mark_no_show), V009 view'ları.
 */
public final class ReceptionDtos {

    private ReceptionDtos() {
    }

    /**
     * V009 vw_today_arrivals_departures satırı. plannedAt: giriş 14.00 / çıkış 12.00 İstanbul
     * saatinin UTC karşılığı (view'da DATEADD ile hesaplanır).
     */
    public record EventResponse(int hotelId, int reservationId, String reservationCode, String roomNumber,
                                String bookerName, String eventType, Instant plannedAt,
                                ReservationStatus reservationStatus) {
    }

    /** V009 vw_room_operational_status satırı. Açık temizlik işi yoksa son üç alan null. */
    public record RoomStatusResponse(int roomId, String roomNumber, int floorNumber, String roomTypeName,
                                     RoomStatus status, Instant lastCleanedAt, Integer openCleaningTaskId,
                                     String openCleaningStatus, Integer assignedStaffId) {
    }

    /** dbo.stays satırının dışa görünümü. actualCheckOutAt açık konaklamada null. */
    public record StayResponse(int id, int reservationId, int hotelId, String roomNumber,
                               Instant actualCheckInAt, Instant actualCheckOutAt) {
    }

    /** @Max(100): V007 usp_add_stay_service aynı sınırı uygular (51010); burada erken ve açık hata. */
    public record AddServiceRequest(@NotNull Integer extraServiceId, @NotNull @Min(1) @Max(100) Integer quantity) {
    }

    /** dbo.stay_services satırı; unitPrice işlem anındaki fiyat (snapshot), lineTotal = adet x fiyat. */
    public record StayServiceResponse(int id, int stayId, int extraServiceId, String serviceName, int quantity,
                                      String unitPrice, String lineTotal, String status, Instant servedAt) {
    }

    /** Gerekçe isteyen işlemler (hizmet iptali, no-show). 300: veritabanı sütun uzunluğu. */
    public record ReasonRequest(@NotBlank @Size(max = 300) String reason) {
    }

    /** Hesaptaki ödeme hareketi: CHARGE (tahsilat) veya REFUND (iade). */
    public record BillPayment(int id, String operationType, String entryType, String methodCode, String amount,
                              Instant createdAt) {
    }

    /** Hesaptaki düzeltme satırı (şimdilik yalnızca LATE_CHECKOUT, V002 CK_stay_adjustments_code). */
    public record BillAdjustment(String code, String description, String amount) {
    }

    /**
     * Konaklama hesabı. Toplamlar V008 dbo.fn_stay_bill'den gelir (tek formül: check-out procedure'ü
     * de aynı fonksiyonu kullanır). balanceAmount > 0 ise check-out'ta bu kadar tahsilat gerekir.
     */
    public record BillResponse(int stayId, int reservationId, String roomAmount, String servicesAmount,
                               String adjustmentsAmount, String totalAmount, String chargedAmount,
                               String refundedAmount, String netPaidAmount, String balanceAmount,
                               List<NightPrice> nights, List<StayServiceResponse> services,
                               List<BillAdjustment> adjustments, List<BillPayment> payments) {
    }

    /**
     * parts: kalan bakiye 0 ise boş liste gönderilir; değilse parçaların toplamı bakiyeye EŞİT
     * olmalıdır (usp_check_out 51004). Geç çıkış seçilirse bakiye son gecenin 2 katı kadar artar;
     * ekran önce hesabı tekrar gösterip tutarı oradan almalıdır.
     */
    public record CheckoutRequest(boolean lateCheckout, @NotNull UUID idempotencyKey,
                                  @NotNull @Size(max = 5) List<@Valid PaymentPart> parts) {
    }

    /** Check-out sonucu: rezervasyon COMPLETED, oda CLEANING (V007 tr_stays_room_status yapar). */
    public record CheckoutResult(int stayId, int reservationId, ReservationStatus reservationStatus,
                                 RoomStatus roomStatus, Instant actualCheckOutAt, BillResponse bill,
                                 @JsonProperty("isDemo") boolean isDemo) {
    }

    /** Otelin satıştaki ek hizmeti (V001 extra_services, is_active = 1). */
    public record ExtraServiceOption(int id, String code, String name, String unitPrice) {
    }
}
