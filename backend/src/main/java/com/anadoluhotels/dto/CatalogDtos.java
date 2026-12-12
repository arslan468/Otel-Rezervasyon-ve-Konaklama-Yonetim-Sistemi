package com.anadoluhotels.dto;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

/**
 * Herkese açık katalog ve müsaitlik yanıtları (docs/project-contract.md bölüm 9.3).
 *
 * PARA NEDEN String? JSON sayıları JavaScript'te double'a çevrilir; 0.1 + 0.2 = 0.30000000000000004
 * gibi yuvarlama hataları para için kabul edilemez. Sözleşme gereği tutarlar "2500.00" biçiminde
 * metin olarak gider; frontend hesap yapmaz, sunucunun tutarını gösterir. money(...) yardımcısı
 * veritabanındaki decimal(12,2) değeri her zaman 2 basamaklı metne çevirir.
 * FİZİKSEL ODA NUMARASI NEDEN YOK? Müsaitlik yanıtı oda TİPİ ve adet verir; hangi odanın
 * verileceğine rezervasyon anında procedure karar verir (usp_create_reservation_hold).
 * Böylece dışarıya otelin oda bazlı doluluk bilgisi sızmaz.
 */
public final class CatalogDtos {

    private CatalogDtos() {
    }

    /** decimal(12,2) -> "2500.00". */
    public static String money(BigDecimal value) {
        return value == null ? null : value.setScale(2, RoundingMode.HALF_UP).toPlainString();
    }

    /** GET /hotels liste öğesi. Görsel ve yorum tabloları bu sürümde yok: kapak null, puan null, yorum 0. */
    public record HotelSummary(Integer id, String code, String name, String city, String coverImageUrl,
                               String averageRating, int reviewCount) {
    }

    public record Amenity(Integer id, String code, String name, String iconKey) {
    }

    /** GET /hotels/{id}: özet + iletişim, saatler ve olanaklar. */
    public record HotelDetail(Integer id, String code, String name, String city, String coverImageUrl,
                              String averageRating, int reviewCount, String address, String phone,
                              String contactEmail, String description, String timezone,
                              String checkInTime, String checkOutTime, List<Amenity> amenities,
                              List<Object> images) {
    }

    /** GET /hotels/{id}/room-types öğesi (yalnızca aktif tipler). */
    public record RoomTypeResponse(Integer id, Integer hotelId, String code, String name, int capacity,
                                   String description, String basePrice) {
    }

    public record NightPrice(LocalDate nightDate, String unitPrice) {
    }

    /** Bir oda tipinin seçilen tarihlerdeki durumu: kaç oda boş, toplam oda bedeli ve gece gece fiyat. */
    public record AvailabilityOption(Integer roomTypeId, String roomTypeName, int capacity, int availableCount,
                                     String roomAmount, List<NightPrice> nights) {
    }

    /** GET /availability. serverTime: istemci saatine güvenmemek için sunucu saati (UTC). */
    public record AvailabilityResponse(Integer hotelId, LocalDate checkInDate, LocalDate checkOutDate, int partySize,
                                       Instant serverTime, List<AvailabilityOption> options) {
    }
}
