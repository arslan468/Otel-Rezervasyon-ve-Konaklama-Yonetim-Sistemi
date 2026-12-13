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
import java.time.LocalDate;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.anadoluhotels.dto.AdminCatalogDtos.HotelRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.HotelResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.SeasonPriceRequest;
import com.anadoluhotels.repository.AdminCatalogRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * AdminCatalogService birim testi.
 *
 * NE TEST EDER:
 *   - Ekleme: INSERT'in döndürdüğü id ile satır geri okunur (sürüm dolu).
 *   - Güncelleme: version yoksa 400; 0 satır + kayıt var -> 409 VERSION_CONFLICT; kayıt yok -> 404.
 *   - Bakım: dolu odayı bakıma alma (sürüm aynı, 0 satır) -> 409 INVALID_STATUS.
 *   - Sezon: bitiş <= başlangıç -> 400 INVALID_DATE_RANGE, veritabanına gidilmez.
 * BAĞLANTILAR: AdminCatalogService, AdminCatalogRepository.
 */
class AdminCatalogServiceTest {

    private final AdminCatalogRepository repo = mock(AdminCatalogRepository.class);
    private final AdminCatalogService service = new AdminCatalogService(repo);
    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");

    private HotelRequest hotel(String version) {
        return new HotelRequest("IZM", "Anadolu İzmir", "İzmir", "Kordon 1", "0232", "izmir@test.local", "Deniz kenarı",
                true, version);
    }

    private HotelResponse saved(String version) {
        return new HotelResponse(5, "IZM", "Anadolu İzmir", "İzmir", "Kordon 1", "0232", "izmir@test.local",
                "Deniz kenarı", true, version);
    }

    @Test
    void createReadsBackWithVersion() {
        when(repo.insertHotel(9, hotel(null))).thenReturn(5);
        when(repo.hotel(5)).thenReturn(Optional.of(saved("00000000000007D1")));
        assertThat(service.createHotel(admin, hotel(null)).version()).isEqualTo("00000000000007D1");
    }

    @Test
    void updateDistinguishesConflictAndMissing() {
        assertThatThrownBy(() -> service.updateHotel(admin, 5, hotel(null))).extracting("code").isEqualTo("VALIDATION_ERROR");
        verify(repo, never()).updateHotel(anyInt(), anyInt(), any());

        when(repo.updateHotel(9, 5, hotel("00000000000007D0"))).thenReturn(0);
        when(repo.hotel(5)).thenReturn(Optional.of(saved("00000000000007D1")));
        assertThatThrownBy(() -> service.updateHotel(admin, 5, hotel("00000000000007D0")))
                .extracting("code").isEqualTo("VERSION_CONFLICT");

        when(repo.updateHotel(9, 6, hotel("00000000000007D0"))).thenReturn(0);
        when(repo.hotel(6)).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.updateHotel(admin, 6, hotel("00000000000007D0")))
                .extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
    }

    @Test
    void occupiedRoomCannotGoToMaintenance() {
        when(repo.setMaintenance(9, 10, true, "00000000000007D1")).thenReturn(0);
        when(repo.room(10)).thenReturn(Optional.of(new RoomResponse(10, 1, 2, "Standart", "101", 1,
                LocalDate.of(2025, 1, 1), RoomStatus.OCCUPIED, true, "00000000000007D1")));
        assertThatThrownBy(() -> service.setMaintenance(admin, 10, true, "00000000000007D1"))
                .extracting("code").isEqualTo("INVALID_STATUS");
    }

    @Test
    void seasonDatesCheckedFirst() {
        SeasonPriceRequest bad = new SeasonPriceRequest(2, "Yaz", LocalDate.of(2027, 7, 1), LocalDate.of(2027, 7, 1),
                new BigDecimal("3000.00"), true, null);
        assertThatThrownBy(() -> service.createSeasonPrice(admin, bad)).extracting("code").isEqualTo("INVALID_DATE_RANGE");
        verify(repo, never()).insertSeasonPrice(anyInt(), any());
    }
}
