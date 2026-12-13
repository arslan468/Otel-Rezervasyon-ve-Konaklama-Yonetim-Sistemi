package com.anadoluhotels.dto;

import java.math.BigDecimal;
import java.time.LocalDate;

import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.fasterxml.jackson.annotation.JsonProperty;

import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * Yönetici katalog ekranlarının istek/yanıt kayıtları (sözleşme 9.3: HotelRequest, RoomTypeRequest,
 * RoomRequest, SeasonPriceRequest, ExtraServiceRequest ve karşılık gelen Response'lar).
 *
 * ORTAK KURALLAR:
 *   - Sınırlar V001 sütun uzunlukları ve CHECK kısıtlarıyla aynı; Java erken ve okunur hata verir,
 *     veritabanı yine son sözü söyler (CHECK ihlali, UNIQUE ihlali 409 DUPLICATE, trigger 51006/51010).
 *   - version: PUT'ta ZORUNLU (row_version onaltılık metni). Formu açtığınızdan beri başka biri
 *     kaydı değiştirdiyse güncelleme 409 VERSION_CONFLICT olur; "son yazan kazanır" hatası olmaz.
 *     POST'ta version gönderilmez (null).
 *   - Silme yok: kayıtlar isActive=false ile pasifleştirilir. Geçmiş rezervasyonlar ve raporlar
 *     bu kayıtlara FK ile bağlı olduğu için fiziksel silme hem FK'ye takılır hem geçmişi bozar.
 *
 * BAĞLANTILAR: AdminCatalogController, AdminCatalogService, AdminCatalogRepository, V001 tabloları,
 * V004 tr_rooms_validate / tr_season_prices_validate.
 */
public final class AdminCatalogDtos {

    private AdminCatalogDtos() {
    }

    /** Para: decimal(12,2) -> en fazla 10 tam + 2 kesir basamak, pozitif. */
    private static final String MIN_MONEY = "0.01";

    // ----------------------------------------------------------------- otel

    /** code: 2–10 büyük harf/rakam (CK_hotels_code_format). Saat ve timezone formda değişmez (sözleşme). */
    public record HotelRequest(
            @NotBlank @Pattern(regexp = "[A-Z0-9]{2,10}") String code,
            @NotBlank @Size(max = 120) String name,
            @NotBlank @Size(max = 60) String city,
            @NotBlank @Size(max = 300) String address,
            @NotBlank @Size(max = 25) String phone,
            @NotBlank @Email @Size(max = 254) String contactEmail,
            @NotBlank @Size(max = 2000) String description,
            @NotNull Boolean isActive,
            String version) {
    }

    public record HotelResponse(int id, String code, String name, String city, String address, String phone,
                                String contactEmail, String description, @JsonProperty("isActive") boolean isActive, String version) {
    }

    // ----------------------------------------------------------------- oda tipi

    /** code: STANDARD / DELUXE / SUITE (CK_room_types_code); kapasite 1–10. */
    public record RoomTypeRequest(
            @NotNull Integer hotelId,
            @NotBlank @Pattern(regexp = "STANDARD|DELUXE|SUITE") String code,
            @NotBlank @Size(max = 80) String name,
            @NotNull @Min(1) @Max(10) Integer capacity,
            @NotBlank @Size(max = 1000) String description,
            @NotNull @DecimalMin(MIN_MONEY) @Digits(integer = 10, fraction = 2) BigDecimal basePrice,
            @NotNull Boolean isActive,
            String version) {
    }

    public record RoomTypeResponse(int id, int hotelId, String code, String name, int capacity, String description,
                                   String basePrice, @JsonProperty("isActive") boolean isActive, String version) {
    }

    // ----------------------------------------------------------------- oda

    /** floorNumber -5..100 (CK_rooms_floor). Oda durumu bu formda değil, ayrı bakım ucunda değişir. */
    public record RoomRequest(
            @NotNull Integer roomTypeId,
            @NotBlank @Size(max = 10) String roomNumber,
            @NotNull @Min(-5) @Max(100) Integer floorNumber,
            @NotNull LocalDate openedOn,
            @NotNull Boolean isActive,
            String version) {
    }

    public record RoomResponse(int id, int hotelId, int roomTypeId, String roomTypeName, String roomNumber,
                               int floorNumber, LocalDate openedOn, RoomStatus status, @JsonProperty("isActive") boolean isActive,
                               String version) {
    }

    /** Bakıma al / bakımdan çıkar. */
    public record MaintenanceRequest(@NotNull Boolean maintenance, @NotBlank String version) {
    }

    // ----------------------------------------------------------------- sezon fiyatı

    /** [startDate, endDate): bitiş günü dahil değil. Aynı oda tipinde çakışan aktif sezon 51006 (409). */
    public record SeasonPriceRequest(
            @NotNull Integer roomTypeId,
            @NotBlank @Size(max = 80) String name,
            @NotNull LocalDate startDate,
            @NotNull LocalDate endDate,
            @NotNull @DecimalMin(MIN_MONEY) @Digits(integer = 10, fraction = 2) BigDecimal nightlyPrice,
            @NotNull Boolean isActive,
            String version) {
    }

    public record SeasonPriceResponse(int id, int roomTypeId, String name, LocalDate startDate, LocalDate endDate,
                                      String nightlyPrice, @JsonProperty("isActive") boolean isActive, String version) {
    }

    // ----------------------------------------------------------------- ek hizmet

    public record ExtraServiceRequest(
            @NotNull Integer hotelId,
            @NotBlank @Pattern(regexp = "[A-Z0-9_]{2,30}") String code,
            @NotBlank @Size(max = 80) String name,
            @NotNull @DecimalMin(MIN_MONEY) @Digits(integer = 10, fraction = 2) BigDecimal unitPrice,
            @NotNull Boolean isActive,
            String version) {
    }

    public record ExtraServiceResponse(int id, int hotelId, String code, String name, String unitPrice,
                                       @JsonProperty("isActive") boolean isActive, String version) {
    }
}
