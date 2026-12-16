package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.anadoluhotels.dto.PaymentDtos.PaymentPart;
import com.anadoluhotels.dto.ReceptionDtos.BillResponse;
import com.anadoluhotels.dto.ReceptionDtos.CheckoutRequest;
import com.anadoluhotels.dto.ReceptionDtos.CheckoutResult;
import com.anadoluhotels.dto.ReceptionDtos.StayResponse;
import com.anadoluhotels.repository.ReceptionRepository;
import com.anadoluhotels.repository.ReservationQueryRepository;
import com.anadoluhotels.security.UserAccount;

import tools.jackson.databind.json.JsonMapper;

/**
 * ReceptionService birim testi (mock repository, veritabanı yok).
 *
 * NE TEST EDER:
 *   - Otel kapsamı: resepsiyon parametresizken kendi oteli, başka otel isterse 403; yönetici
 *     hotelId vermezse 400, verirse o otel.
 *   - Başka otelin konaklaması (hesap, hizmet, check-out) 404 ve procedure'e hiç gidilmez.
 *   - Check-out: bakiye ödemesi JSON'a çevrilip procedure'e gider; yanıtta COMPLETED + CLEANING
 *     + çıkış zamanı + güncel hesap; kalan bakiye yoksa "[]" gönderilir.
 *   - Hizmet iptali: gerekçe kırpılır, başka otelin hizmet satırı 404.
 * BAĞLANTILAR: ReceptionService, ReceptionRepository, PaymentPartsJson, V007/V008 procedure'leri.
 */
class ReceptionServiceTest {

    private final ReceptionRepository repo = mock(ReceptionRepository.class);
    private final ReservationService reservations = mock(ReservationService.class);
    private final ReservationQueryRepository queries = mock(ReservationQueryRepository.class);
    private final ReceptionService service = new ReceptionService(repo, reservations,
            new PaymentPartsJson(JsonMapper.builder().build()), queries);

    private final UserAccount reception = new UserAccount(7, "r@test.local", "h", Role.RECEPTION, true, null, 3, 1, "Resepsiyon");
    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");
    private final UUID key = UUID.fromString("9760e103-52ae-4a28-9c60-313f64e0ceba");

    private final Instant in = Instant.parse("2026-12-10T11:00:00Z");
    private final Instant out = Instant.parse("2026-12-13T08:30:00Z");

    private BillResponse bill(String balance) {
        return new BillResponse(51, 100, "5000.00", "600.00", "0.00", "5600.00", "5000.00", "0.00", "5000.00",
                balance, List.of(), List.of(), List.of(), List.of());
    }

    @Test
    void hotelScopeRules() {
        assertThat(ReceptionService.resolveHotel(reception, null)).isEqualTo(1);
        assertThat(ReceptionService.resolveHotel(reception, 1)).isEqualTo(1);
        assertThatThrownBy(() -> ReceptionService.resolveHotel(reception, 2))
                .extracting("status").isEqualTo(HttpStatus.FORBIDDEN);
        assertThatThrownBy(() -> ReceptionService.resolveHotel(admin, null))
                .extracting("code").isEqualTo("VALIDATION_ERROR");
        assertThat(ReceptionService.resolveHotel(admin, 4)).isEqualTo(4);
    }

    // 14. gün: rezervasyonun konaklaması. Önce rezervasyon erişim kontrolü (başka otel -> 404,
    // ReservationService.requireAccessible), sonra stays satırı; check-in yoksa 404.
    @Test
    void stayForReservationChecksAccessThenStay() {
        when(repo.stayByReservation(100)).thenReturn(Optional.of(new StayResponse(51, 100, 1, "101", in, null)));
        assertThat(service.stayForReservation(reception, 100).id()).isEqualTo(51);
        verify(reservations).requireAccessible(reception, 100);

        when(repo.stayByReservation(101)).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.stayForReservation(reception, 101))
                .extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
    }

    @Test
    void foreignStayIsNotFoundAndNeverReachesProcedure() {
        when(repo.stay(51)).thenReturn(Optional.of(new StayResponse(51, 100, 2, "201", in, null)));   // otel 2
        assertThatThrownBy(() -> service.bill(reception, 51)).extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
        assertThatThrownBy(() -> service.addService(reception, 51, 3, 1)).extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
        assertThatThrownBy(() -> service.checkOut(reception, 51, new CheckoutRequest(false, key, List.of())))
                .extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
        verify(repo, never()).addService(anyInt(), anyInt(), anyInt(), anyInt());
        verify(repo, never()).checkOut(anyInt(), anyInt(), anyBoolean(), anyString());
    }

    @Test
    void checkOutSendsBalancePaymentAndReturnsCompleted() {
        when(repo.stay(51)).thenReturn(Optional.of(new StayResponse(51, 100, 1, "101", in, null)),
                Optional.of(new StayResponse(51, 100, 1, "101", in, out)));   // ikinci okuma: çıkış yapılmış
        when(repo.bill(7, 51)).thenReturn(Optional.of(bill("0.00")));

        CheckoutResult r = service.checkOut(reception, 51,
                new CheckoutRequest(false, key, List.of(new PaymentPart("CARD", new BigDecimal("600.00")))));

        verify(repo).checkOut(7, 51, false, "[{\"methodCode\":\"CARD\",\"amount\":600.00}]");
        assertThat(r.reservationStatus()).isEqualTo(ReservationStatus.COMPLETED);
        assertThat(r.roomStatus()).isEqualTo(RoomStatus.CLEANING);
        assertThat(r.actualCheckOutAt()).isEqualTo(out);
        assertThat(r.bill().balanceAmount()).isEqualTo("0.00");
        assertThat(r.isDemo()).isTrue();
    }

    @Test
    void zeroBalanceCheckOutSendsEmptyArray() {
        when(repo.stay(51)).thenReturn(Optional.of(new StayResponse(51, 100, 1, "101", in, out)));
        when(repo.bill(9, 51)).thenReturn(Optional.of(bill("0.00")));
        service.checkOut(admin, 51, new CheckoutRequest(true, key, List.of()));
        verify(repo).checkOut(9, 51, true, "[]");
    }

    @Test
    void voidServiceChecksHotelAndTrimsReason() {
        when(repo.stayServiceHotel(70)).thenReturn(Optional.of(2));
        assertThatThrownBy(() -> service.voidService(reception, 70, "yanlış oda"))
                .extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
        verify(repo, never()).voidService(anyInt(), anyInt(), anyString());

        when(repo.stayServiceHotel(71)).thenReturn(Optional.of(1));
        when(repo.stayService(71)).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.voidService(reception, 71, "  yanlış oda  "));
        verify(repo).voidService(7, 71, "yanlış oda");
    }
}
