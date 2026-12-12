package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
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
import org.springframework.http.HttpStatus;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.anadoluhotels.dto.ReservationDtos.CreateReservationRequest;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationSummary;
import com.anadoluhotels.repository.ReservationQueryRepository;
import com.anadoluhotels.repository.ReservationQueryRepository.HoldResult;
import com.anadoluhotels.repository.ReservationQueryRepository.ReservationAccess;
import com.anadoluhotels.repository.ReservationQueryRepository.Scope;
import com.anadoluhotels.security.UserAccount;

/**
 * ReservationService birim testi (mock repository, veritabanı yok).
 *
 * NE TEST EDER:
 *   - GUEST rezervasyonu: gövdedeki bookerGuestId YOK SAYILIR, token'daki misafir kullanılır
 *     (başkası adına rezervasyon açma girişimi etkisiz).
 *   - Personel bookerGuestId vermezse 400; verirse o misafir adına açılır.
 *   - Giriş >= çıkış: procedure'e gitmeden 400 INVALID_DATE_RANGE.
 *   - Görüntüleme yetkisi: başka misafirin / başka otelin rezervasyonu 404 (403 değil: varlık sızmaz),
 *     ADMIN her şeyi görür. Misafir görünümünde oda numarası gizli, personelde açık.
 *   - Rezervasyonlarım: sayfa boyutu sınırı ve sayfalı yanıtın alanları.
 * BAĞLANTILAR: ReservationService, ReservationQueryRepository, V005 fn_actor_can_act.
 */
class ReservationServiceTest {

    private final ReservationQueryRepository repo = mock(ReservationQueryRepository.class);
    private final Clock clock = Clock.fixed(Instant.parse("2026-12-12T07:00:00Z"), ZoneOffset.UTC);
    private final ReservationService service = new ReservationService(repo, clock);

    // Kullanıcılar: misafir (guest 11), İstanbul resepsiyonu (otel 1), genel müdür (otel yok).
    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");
    private final UserAccount reception = new UserAccount(7, "r@test.local", "h", Role.RECEPTION, true, null, 3, 1, "Resepsiyon");
    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");

    private final LocalDate in = LocalDate.of(2026, 12, 20);
    private final LocalDate out = LocalDate.of(2026, 12, 22);

    private ReservationResponse detail(int id) {
        return new ReservationResponse(id, "AH-TEST", 1, "Anadolu İstanbul", "Standart", in, out, 2,
                ReservationStatus.PENDING, "2500.00", Instant.parse("2026-12-12T07:30:00Z"), null, null,
                Instant.parse("2026-12-12T07:00:00Z"),
                List.of(new NightPrice(in, "1250.00"), new NightPrice(in.plusDays(1), "1250.00")),
                List.of(), "00000000000007D1", "101");
    }

    @Test
    void guestBooksForThemselvesEvenIfBodySaysOtherwise() {
        when(repo.createHold(5, 11, 1, in, out, 2))
                .thenReturn(new HoldResult(100, "AH-TEST", Instant.parse("2026-12-12T07:30:00Z"), new BigDecimal("2500.00")));
        when(repo.findDetail(100)).thenReturn(Optional.of(detail(100)));

        // bookerGuestId = 999 (başka bir misafir) gönderildi; yine de 11 adına açılmalı.
        ReservationResponse r = service.create(guest, new CreateReservationRequest(1, in, out, 2, 999));

        verify(repo).createHold(5, 11, 1, in, out, 2);
        assertThat(r.roomNumber()).isNull();                         // misafir oda numarasını görmez
        assertThat(r.serverTime()).isEqualTo(clock.instant());      // geri sayım için sunucu saati
        assertThat(r.roomAmount()).isEqualTo("2500.00");
    }

    @Test
    void staffMustNameTheGuest() {
        assertThatThrownBy(() -> service.create(reception, new CreateReservationRequest(1, in, out, 2, null)))
                .isInstanceOf(DomainException.class)
                .extracting("code").isEqualTo("VALIDATION_ERROR");
        verify(repo, never()).createHold(anyInt(), anyInt(), anyInt(), org.mockito.ArgumentMatchers.any(),
                org.mockito.ArgumentMatchers.any(), anyInt());

        when(repo.createHold(7, 42, 1, in, out, 2))
                .thenReturn(new HoldResult(101, "AH-T2", Instant.parse("2026-12-12T07:30:00Z"), new BigDecimal("2500.00")));
        when(repo.findDetail(101)).thenReturn(Optional.of(detail(101)));
        ReservationResponse r = service.create(reception, new CreateReservationRequest(1, in, out, 2, 42));
        assertThat(r.roomNumber()).isEqualTo("101");                // personel oda numarasını görür
    }

    @Test
    void reversedDatesAreRejectedBeforeDatabase() {
        assertThatThrownBy(() -> service.create(guest, new CreateReservationRequest(1, out, in, 2, null)))
                .isInstanceOf(DomainException.class)
                .extracting("code").isEqualTo("INVALID_DATE_RANGE");
    }

    @Test
    void othersReservationsLookLikeNotFound() {
        when(repo.findAccess(100)).thenReturn(Optional.of(new ReservationAccess(100, 2, 77)));   // otel 2, misafir 77

        // Misafir 11 başkasının rezervasyonunu, otel 1 resepsiyonu otel 2'ninkini göremez: ikisi de 404.
        for (UserAccount u : List.of(guest, reception)) {
            assertThatThrownBy(() -> service.get(u, 100))
                    .isInstanceOf(DomainException.class)
                    .extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
        }
        // Yönetici tüm otelleri görür.
        when(repo.findDetail(100)).thenReturn(Optional.of(detail(100)));
        assertThat(service.get(admin, 100).roomNumber()).isEqualTo("101");
        // Hiç olmayan rezervasyon da aynı 404.
        when(repo.findAccess(404)).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.get(admin, 404)).extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
    }

    @Test
    void accessRuleMatchesFnActorCanAct() {
        ReservationAccess own = new ReservationAccess(1, 1, 11);
        assertThat(ReservationService.canAccess(guest, own)).isTrue();
        assertThat(ReservationService.canAccess(reception, own)).isTrue();
        assertThat(ReservationService.canAccess(guest, new ReservationAccess(1, 1, 12))).isFalse();
        assertThat(ReservationService.canAccess(reception, new ReservationAccess(1, 2, 11))).isFalse();
        assertThat(ReservationService.canAccess(admin, new ReservationAccess(1, 4, 99))).isTrue();
    }

    @Test
    void myReservationsArePagedAndBounded() {
        ReservationSummary s = new ReservationSummary(100, "AH-TEST", 1, "Anadolu İstanbul", "Standart", in, out, 2,
                ReservationStatus.CONFIRMED, "2500.00");
        when(repo.guestReservations(11, Scope.ACTIVE, 0, 20)).thenReturn(List.of(s));
        when(repo.countGuestReservations(11, Scope.ACTIVE)).thenReturn(1L);

        PageResponse<ReservationSummary> p = service.mine(guest, Scope.ACTIVE, 0, 20);
        assertThat(p.items()).containsExactly(s);
        assertThat(p.totalElements()).isEqualTo(1);

        assertThatThrownBy(() -> service.mine(guest, Scope.ALL, 0, 500))
                .extracting("code").isEqualTo("VALIDATION_ERROR");
        assertThatThrownBy(() -> service.mine(reception, Scope.ALL, 0, 20))
                .extracting("status").isEqualTo(HttpStatus.FORBIDDEN);
    }
}
