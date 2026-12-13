package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.junit.jupiter.api.Test;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.PaymentDtos.CancelRequest;
import com.anadoluhotels.dto.PaymentDtos.CancellationResult;
import com.anadoluhotels.dto.PaymentDtos.PaymentPart;
import com.anadoluhotels.dto.PaymentDtos.PaymentRequest;
import com.anadoluhotels.dto.PaymentDtos.PaymentResult;
import com.anadoluhotels.repository.PaymentRepository;
import com.anadoluhotels.repository.PaymentRepository.CancelRow;
import com.anadoluhotels.repository.PaymentRepository.PayRow;
import com.anadoluhotels.security.UserAccount;

import tools.jackson.databind.json.JsonMapper;

/**
 * PaymentService birim testi (mock repository ve mock ReservationService).
 *
 * NE TEST EDER:
 *   - Bölünmüş ödeme JSON'u V006'daki OPENJSON alan adlarıyla (methodCode, amount) ve tutarlar
 *     ondalık hassasiyeti bozulmadan (4000.00) üretilir.
 *   - Başarılı ödeme: durum CONFIRMED, işlem no, ödenen/net ödenen "5000.00", isDemo true.
 *   - Erişimi olmayan kullanıcı (404) procedure'e HİÇ ulaşmaz.
 *   - İptal: gerekçe baştaki/sondaki boşluklardan arındırılır, iade ve net ödenen döner.
 * BAĞLANTILAR: PaymentService, PaymentRepository, ReservationService.requireAccessible.
 */
class PaymentServiceTest {

    private final ReservationService reservations = mock(ReservationService.class);
    private final PaymentRepository repo = mock(PaymentRepository.class);
    private final PaymentService service = new PaymentService(reservations, repo, new PaymentPartsJson(JsonMapper.builder().build()));

    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");
    private final UUID key = UUID.fromString("35fbfe91-1486-4f79-8dbf-6565879a9f60");

    private final List<PaymentPart> split = List.of(
            new PaymentPart("CARD", new BigDecimal("4000.00")),
            new PaymentPart("CASH", new BigDecimal("1000.00")));

    @Test
    void partsJsonMatchesOpenJsonColumns() {
        assertThat(new PaymentPartsJson(JsonMapper.builder().build()).toJson(split))
                .isEqualTo("[{\"methodCode\":\"CARD\",\"amount\":4000.00},{\"methodCode\":\"CASH\",\"amount\":1000.00}]");
    }

    @Test
    void successfulPaymentIsConfirmed() {
        Instant confirmed = Instant.parse("2026-12-12T07:10:00Z");
        when(repo.pay(5, 100, new PaymentPartsJson(JsonMapper.builder().build()).toJson(split)))
                .thenReturn(new PayRow(100, "CONFIRMED", confirmed, new BigDecimal("5000.00")));
        when(repo.roomPaymentOperationId(100)).thenReturn(31);
        when(repo.netPaid(100)).thenReturn(new BigDecimal("5000.00"));

        PaymentResult r = service.pay(guest, 100, new PaymentRequest(key, split));

        assertThat(r.status()).isEqualTo(ReservationStatus.CONFIRMED);
        assertThat(r.operationId()).isEqualTo(31);
        assertThat(r.paidAmount()).isEqualTo("5000.00");
        assertThat(r.netPaidAmount()).isEqualTo("5000.00");
        assertThat(r.confirmedAt()).isEqualTo(confirmed);
        assertThat(r.isDemo()).isTrue();
    }

    @Test
    void noAccessNeverReachesProcedure() {
        when(reservations.requireAccessible(guest, 200)).thenThrow(DomainException.notFound("Rezervasyon bulunamadı."));
        assertThatThrownBy(() -> service.pay(guest, 200, new PaymentRequest(key, split)))
                .isInstanceOf(DomainException.class);
        assertThatThrownBy(() -> service.cancel(guest, 200, new CancelRequest("plan değişti", key)))
                .isInstanceOf(DomainException.class);
        verify(repo, never()).pay(anyInt(), anyInt(), anyString());
        verify(repo, never()).cancel(anyInt(), anyInt(), anyString());
    }

    @Test
    void cancelTrimsReasonAndReportsRefund() {
        when(repo.cancel(5, 100, "plan değişti")).thenReturn(new CancelRow(100, "CANCELLED", new BigDecimal("2500")));
        when(repo.netPaid(100)).thenReturn(new BigDecimal("2500.00"));

        CancellationResult r = service.cancel(guest, 100, new CancelRequest("  plan değişti  ", key));

        assertThat(r.status()).isEqualTo(ReservationStatus.CANCELLED);
        assertThat(r.refundAmount()).isEqualTo("2500.00");   // %50 iade, 2 basamaklı metin
        assertThat(r.netPaidAmount()).isEqualTo("2500.00");
        assertThat(r.isDemo()).isTrue();
    }
}
