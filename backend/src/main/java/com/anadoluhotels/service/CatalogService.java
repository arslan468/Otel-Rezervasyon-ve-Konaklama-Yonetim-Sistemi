package com.anadoluhotels.service;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.CatalogDtos;
import com.anadoluhotels.dto.CatalogDtos.AvailabilityOption;
import com.anadoluhotels.dto.CatalogDtos.AvailabilityResponse;
import com.anadoluhotels.dto.CatalogDtos.HotelDetail;
import com.anadoluhotels.dto.CatalogDtos.HotelSummary;
import com.anadoluhotels.dto.CatalogDtos.RoomTypeResponse;
import com.anadoluhotels.repository.CatalogQueryRepository;
import com.anadoluhotels.repository.CatalogQueryRepository.AvailableRoom;

/**
 * Herkese açık katalog ve müsaitlik iş akışı.
 *
 * MÜSAİTLİK ADIMLARI:
 *   1) Basit girdi kontrolü (giriş < çıkış) -> 400 INVALID_DATE_RANGE. Asıl doğrulama (geçmiş
 *      tarih, 30 gece sınırı, kapasite) procedure'de; buradaki kontrol yalnızca daha açık bir kod verir.
 *   2) Otel aktif mi? Değilse 404 (pasif otel dışarıya "yok" görünür).
 *   3) usp_find_available_rooms: boş FİZİKSEL odaların listesi (oda başına bir satır).
 *   4) Satırlar oda tipine göre gruplanır: availableCount = o tipte kaç boş oda; roomAmount
 *      tipin toplam oda bedeli (aynı tipteki her oda aynı fiyatta olduğu için ilk satırınki).
 *   5) Her tip için gece gece fiyat (fn_night_prices) eklenir; oda numaraları dışarı verilmez.
 * Sonuç boş liste olabilir ("bu tarihlerde boş oda yok"); bu hata değildir, 200 döner.
 *
 * BAĞLANTILAR: CatalogController, CatalogQueryRepository, V005, CatalogServiceTest.
 */
@Service
public class CatalogService {

    private final CatalogQueryRepository catalog;
    private final Clock clock;

    public CatalogService(CatalogQueryRepository catalog, Clock clock) {
        this.catalog = catalog;
        this.clock = clock;
    }

    public List<HotelSummary> hotels() {
        return catalog.activeHotels();
    }

    public HotelDetail hotel(int hotelId) {
        return catalog.hotelDetail(hotelId).orElseThrow(() -> DomainException.notFound("Otel bulunamadı."));
    }

    public List<RoomTypeResponse> roomTypes(int hotelId) {
        hotel(hotelId);   // otel yoksa/pasifse 404 (boş liste yerine)
        return catalog.activeRoomTypes(hotelId);
    }

    public AvailabilityResponse availability(int hotelId, Integer roomTypeId, LocalDate checkIn, LocalDate checkOut,
                                             int partySize) {
        if (!checkIn.isBefore(checkOut)) {
            throw DomainException.badRequest("INVALID_DATE_RANGE", "Çıkış tarihi giriş tarihinden sonra olmalıdır.");
        }
        hotel(hotelId);
        List<AvailableRoom> rooms = catalog.availableRooms(hotelId, roomTypeId, checkIn, checkOut, partySize);

        // Oda tipi id -> o tipin boş odaları (LinkedHashMap: procedure'ün sıralaması korunur).
        Map<Integer, List<AvailableRoom>> byType = new LinkedHashMap<>();
        for (AvailableRoom room : rooms) {
            byType.computeIfAbsent(room.roomTypeId(), k -> new ArrayList<>()).add(room);
        }
        Map<Integer, RoomTypeResponse> types = new LinkedHashMap<>();
        for (RoomTypeResponse t : catalog.activeRoomTypes(hotelId)) {
            types.put(t.id(), t);
        }

        List<AvailabilityOption> options = new ArrayList<>();
        for (Map.Entry<Integer, List<AvailableRoom>> e : byType.entrySet()) {
            RoomTypeResponse type = types.get(e.getKey());
            if (type == null) {
                continue;   // procedure ile tip listesi arasında tip pasifleştiyse: güvenli tarafta kal
            }
            options.add(new AvailabilityOption(type.id(), type.name(), type.capacity(), e.getValue().size(),
                    CatalogDtos.money(e.getValue().get(0).totalRoomAmount()),
                    catalog.nightPrices(type.id(), checkIn, checkOut)));
        }
        return new AvailabilityResponse(hotelId, checkIn, checkOut, partySize, Instant.now(clock), options);
    }
}
