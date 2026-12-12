package com.anadoluhotels.dto;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

import com.anadoluhotels.common.DomainEnums.DocumentType;
import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.fasterxml.jackson.annotation.JsonInclude;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;

/**
 * Rezervasyon uç noktalarının istek/yanıt kayıtları (docs/project-contract.md bölüm 9.3).
 *
 * NE TAŞIR:
 *   - CreateReservationRequest : POST /reservations gövdesi (oda TİPİ seçilir, fiziksel oda değil).
 *   - ReservationSummary       : liste satırı (GET /me/reservations).
 *   - ReservationResponse      : tek rezervasyonun ayrıntısı (geceler, konaklayanlar, sürüm).
 *   - PaymentMethodResponse    : GET /payment-methods satırı (ödeme ekranındaki seçenekler).
 *
 * NEDEN ayrı DTO, tablo satırı değil? reservations tablosunda room_id var; misafire oda numarası
 * gösterilmez (oda girişte belli olur, ayrıca otelin oda bazlı doluluk bilgisi sızmasın).
 * roomNumber yalnızca personel görünümünde dolu, misafirde null ve JSON'a hiç yazılmaz
 * (@JsonInclude NON_NULL). Para alanları CatalogDtos.money(...) ile "1250.00" metnine çevrilir.
 *
 * BAĞLANTILAR: ReservationController, ReservationService, ReservationQueryRepository;
 * V002 reservations / reservation_nights / reservation_guests, V005 usp_create_reservation_hold.
 */
public final class ReservationDtos {

    private ReservationDtos() {
    }

    /**
     * POST /api/v1/reservations gövdesi.
     * bookerGuestId: GUEST için DİKKATE ALINMAZ (token'daki misafir kullanılır, başkası adına
     * rezervasyon açılamaz); RECEPTION/ADMIN için zorunludur (telefonla gelen misafir adına).
     * @Max(10): V001 room_types kapasite üst sınırıyla aynı; asıl kapasite kontrolü procedure'de
     * (51005 CAPACITY_EXCEEDED). Tarih kuralları (geçmiş tarih, en fazla 30 gece) da procedure'de.
     */
    public record CreateReservationRequest(
            @NotNull Integer roomTypeId,
            @NotNull LocalDate checkInDate,
            @NotNull LocalDate checkOutDate,
            @NotNull @Min(1) @Max(10) Integer partySize,
            Integer bookerGuestId) {
    }

    /** Liste satırı. roomAmount: reservation_nights.unit_price toplamı (rezervasyon anındaki fiyat). */
    public record ReservationSummary(
            int id,
            String reservationCode,
            int hotelId,
            String hotelName,
            String roomTypeName,
            LocalDate checkInDate,
            LocalDate checkOutDate,
            int partySize,
            ReservationStatus status,
            String roomAmount) {
    }

    /** Konaklayan kişi (reservation_guests + guests). position 1 = rezervasyonu yapan/ana misafir. */
    public record Occupant(
            int position,
            String firstName,
            String lastName,
            DocumentType documentType,
            String documentCountry,
            String documentNumber,
            LocalDate birthDate) {
    }

    /**
     * Ayrıntı yanıtı.
     * holdExpiresAt + serverTime: frontend ödeme ekranındaki geri sayımı İSTEMCİ saatine değil
     * sunucu saatine göre hesaplasın diye ikisi birlikte döner (kullanıcının saati yanlış olabilir).
     * version: reservations.row_version (rowversion) değerinin onaltılık metni; 11. gündeki
     * konaklayan güncelleme ucu iyimser kilitleme (51008 VERSION_CONFLICT) için bunu geri ister.
     */
    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record ReservationResponse(
            int id,
            String reservationCode,
            int hotelId,
            String hotelName,
            String roomTypeName,
            LocalDate checkInDate,
            LocalDate checkOutDate,
            int partySize,
            ReservationStatus status,
            String roomAmount,
            Instant holdExpiresAt,
            Instant serverTime,
            Instant confirmedAt,
            Instant createdAt,
            List<NightPrice> nights,
            List<Occupant> occupants,
            String version,
            String roomNumber) {

        /** Aynı rezervasyonu oda numarası gizlenmiş olarak verir (misafir görünümü). */
        public ReservationResponse withoutRoomNumber() {
            return new ReservationResponse(id, reservationCode, hotelId, hotelName, roomTypeName, checkInDate,
                    checkOutDate, partySize, status, roomAmount, holdExpiresAt, serverTime, confirmedAt, createdAt,
                    nights, occupants, version, null);
        }
    }

    /** GET /payment-methods satırı: V001 payment_methods (CASH, CARD, BANK_TRANSFER), yalnız aktifler. */
    public record PaymentMethodResponse(String code, String name) {
    }
}
