package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.Test;

import com.anadoluhotels.dto.CatalogDtos.AvailabilityResponse;
import com.anadoluhotels.dto.CatalogDtos.HotelDetail;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.anadoluhotels.dto.CatalogDtos.RoomTypeResponse;
import com.anadoluhotels.repository.CatalogQueryRepository;
import com.anadoluhotels.repository.CatalogQueryRepository.AvailableRoom;

/**
 * CatalogService birim testi (mock repository).
 *
 * NE TEST EDER:
 *   - Müsaitlik: procedure'ün oda başına satırları oda TİPİNE göre gruplanır (adet doğru),
 *     tutar "2500.00" biçiminde metin, gece fiyatları eklenir, sunucu saati yanıtta.
 *   - Giriş >= çıkış: procedure'e gitmeden 400 INVALID_DATE_RANGE.
 *   - Pasif/olmayan otel: 404 NOT_FOUND.
 * BAĞLANTILAR: CatalogService, CatalogQueryRepository, V005 usp_find_available_rooms.
 */
class CatalogServiceTest {

    private final CatalogQueryRepository repo = mock(CatalogQueryRepository.class);
    private final Clock clock = Clock.fixed(Instant.parse("2026-12-12T07:00:00Z"), ZoneOffset.UTC);
    private final CatalogService service = new CatalogService(repo, clock);

    private final LocalDate in = LocalDate.of(2026, 12, 20);
    private final LocalDate out = LocalDate.of(2026, 12, 22);

    private void hotelExists() {
        when(repo.hotelDetail(1)).thenReturn(Optional.of(new HotelDetail(1, "IST", "İstanbul", "İstanbul", null, null, 0,
                "a", "p", "e", "d", "Europe/Istanbul", "14:00", "12:00", List.of(), List.of())));
    }

    @Test
    void availabilityGroupsRoomsByType() {
        hotelExists();
        when(repo.availableRooms(1, null, in, out, 2)).thenReturn(List.of(
                new AvailableRoom(101, 1, new BigDecimal("2500.00")),
                new AvailableRoom(102, 1, new BigDecimal("2500.00")),
                new AvailableRoom(103, 1, new BigDecimal("2500.00")),
                new AvailableRoom(201, 2, new BigDecimal("4000")) ));
        when(repo.activeRoomTypes(1)).thenReturn(List.of(
                new RoomTypeResponse(1, 1, "STANDARD", "Standart", 2, "x", "1250.00"),
                new RoomTypeResponse(2, 1, "DELUXE", "Deluxe", 3, "y", "2000.00")));
        when(repo.nightPrices(anyInt(), any(), any())).thenReturn(List.of(
                new NightPrice(in, "1250.00"), new NightPrice(in.plusDays(1), "1250.00")));

        AvailabilityResponse r = service.availability(1, null, in, out, 2);

        assertThat(r.options()).hasSize(2);
        assertThat(r.options().get(0).roomTypeName()).isEqualTo("Standart");
        assertThat(r.options().get(0).availableCount()).isEqualTo(3);
        assertThat(r.options().get(0).roomAmount()).isEqualTo("2500.00");
        assertThat(r.options().get(1).availableCount()).isEqualTo(1);
        assertThat(r.options().get(1).roomAmount()).isEqualTo("4000.00");   // her zaman 2 basamak
        assertThat(r.options().get(0).nights()).hasSize(2);
        assertThat(r.serverTime()).isEqualTo(Instant.parse("2026-12-12T07:00:00Z"));
    }

    @Test
    void reversedDatesRejectedBeforeDatabase() {
        assertThatThrownBy(() -> service.availability(1, null, out, in, 2))
                .hasFieldOrPropertyWithValue("code", "INVALID_DATE_RANGE");
        verify(repo, never()).availableRooms(anyInt(), any(), any(), any(), anyInt());
    }

    @Test
    void unknownHotelIs404() {
        when(repo.hotelDetail(99)).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.roomTypes(99)).hasFieldOrPropertyWithValue("code", "NOT_FOUND");
    }
}
