package com.anadoluhotels.dto;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.fasterxml.jackson.annotation.JsonProperty;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * Demo ödeme ve iptal uçlarının istek/yanıt kayıtları (docs/project-contract.md bölüm 9.3).
 *
 * NE TAŞIR:
 *   - PaymentRequest     : POST /reservations/{id}/demo-payment gövdesi (tek veya bölünmüş ödeme).
 *   - PaymentResult      : ödeme sonucu (CONFIRMED, işlem no, ödenen ve net ödenen tutar).
 *   - CancelRequest      : POST /reservations/{id}/cancel gövdesi (gerekçe zorunlu).
 *   - CancellationResult : iptal sonucu (iade tutarı ve iade sonrası net ödenen).
 *
 * NEDEN istemciden "beklenen toplam" ALINMIYOR? Tutarın doğruluğunu sunucu bilir: procedure
 * (V006 usp_pay_reservation) parçaların toplamını reservation_nights toplamıyla karşılaştırır,
 * eşit değilse 51004 -> 400 PAYMENT_AMOUNT_MISMATCH. İstemci "şu kadar ödüyorum" der, sunucu doğrular.
 *
 * isDemo NEDEN HER ZAMAN true? Gerçek bir ödeme sağlayıcısı (banka/POS) yok; payments.is_demo
 * sütunu CHECK (is_demo = 1) ile yalnızca demo kayda izin verir (V002 CK_payments_demo_only).
 * Ekranda "Demo ödeme" etiketi bu alandan gösterilir.
 *
 * BAĞLANTILAR: PaymentController, PaymentService, PaymentRepository, V006 procedure'leri,
 * V009 vw_reservation_balance (net ödenen).
 */
public final class PaymentDtos {

    private PaymentDtos() {
    }

    /**
     * Bir ödeme parçası. methodCode: payment_methods.code (CASH, CARD, BANK_TRANSFER).
     * @Pattern: yalnızca büyük harf/alt çizgi; geçersiz yöntem yine de procedure'de 51010 ile reddedilir.
     * @Digits(10,2): decimal(12,2) sütununa sığan değer (10 tam + 2 kesir basamak).
     */
    public record PaymentPart(
            @NotBlank @Pattern(regexp = "[A-Z_]{1,30}") String methodCode,
            @NotNull @DecimalMin(value = "0.01") @Digits(integer = 10, fraction = 2) BigDecimal amount) {
    }

    /**
     * idempotencyKey: istemcinin her "Öde" tıklamasında ürettiği UUID. Aynı isteğin tekrarı (ağ
     * kopması, çift tıklama) aynı anahtarla gelir. Asıl çift tahsilat koruması veritabanında:
     * UNIQUE(reservation_id, operation_type) ikinci ROOM_PAYMENT işlemini imkânsız kılar ve procedure
     * tekrar çağrıda İLK sonucu döner (docs/decisions.md 12 Aralık kaydı).
     * @Size(max=5): bir ödeme en fazla 5 parçaya bölünebilir (makul sınır, kötüye kullanım önlemi).
     */
    public record PaymentRequest(
            @NotNull UUID idempotencyKey,
            @NotEmpty @Size(max = 5) List<@Valid PaymentPart> parts) {
    }

    /**
     * @JsonProperty("isDemo"): Jackson "isX" adlı boolean alanı "x" diye yazabilir; sözleşmedeki ad
     * tam olarak isDemo olduğu için açıkça belirtildi (PaymentControllerTest doğrular).
     */
    public record PaymentResult(
            int reservationId,
            ReservationStatus status,
            Integer operationId,
            String paidAmount,
            String netPaidAmount,
            Instant confirmedAt,
            @JsonProperty("isDemo") boolean isDemo) {
    }

    /** reason: reservations.cancellation_reason nvarchar(300) ile aynı sınır. */
    public record CancelRequest(
            @NotBlank @Size(max = 300) String reason,
            @NotNull UUID idempotencyKey) {
    }

    public record CancellationResult(
            int reservationId,
            ReservationStatus status,
            String refundAmount,
            String netPaidAmount,
            @JsonProperty("isDemo") boolean isDemo) {
    }
}
