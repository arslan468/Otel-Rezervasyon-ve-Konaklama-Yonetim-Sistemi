package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.Test;

import com.anadoluhotels.common.DomainEnums.DocumentType;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.dto.OccupantDtos.GuestRequest;
import com.anadoluhotels.repository.OccupantRepository;
import com.anadoluhotels.repository.OccupantRepository.LockedReservation;
import com.anadoluhotels.repository.UserAccountRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * OccupantService birim testi.
 *
 * NE TEST EDER:
 *   - Belgesi kayıtlı kişi mevcut kayda bağlanır (yeni guests satırı yok), yeni kişi eklenir;
 *     ülke kodu büyük harfe çevrilir; sıra korunur (position 1, 2).
 *   - Kişi sayısı party_size'ı aşarsa 400 CAPACITY_EXCEEDED, listede aynı belge iki kezse 400.
 *   - Bitmiş (COMPLETED) rezervasyonda 409 INVALID_STATUS; hiçbir yazma yapılmaz.
 * BAĞLANTILAR: OccupantService, OccupantRepository, UserAccountRepository.insertGuest.
 */
class OccupantServiceTest {

    private final ReservationService reservations = mock(ReservationService.class);
    private final OccupantRepository repo = mock(OccupantRepository.class);
    private final UserAccountRepository guests = mock(UserAccountRepository.class);
    private final OccupantService service = new OccupantService(reservations, repo, guests);
    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");

    private GuestRequest person(String number, String country) {
        return new GuestRequest("Demo", "Kişi", DocumentType.PASSPORT, country, number, LocalDate.of(2000, 1, 1), null, " ");
    }

    @Test
    void existingGuestIsLinkedNewOneInserted() {
        when(repo.lockReservation(100)).thenReturn(Optional.of(new LockedReservation("CONFIRMED", 2)));
        when(repo.findGuestId("PASSPORT", "TR", "P1")).thenReturn(Optional.of(11));
        when(repo.findGuestId("PASSPORT", "TR", "P2")).thenReturn(Optional.empty());
        when(guests.insertGuest("Demo", "Kişi", "PASSPORT", "TR", "P2", LocalDate.of(2000, 1, 1), null, null)).thenReturn(90);

        service.replace(guest, 100, List.of(person("P1", "tr"), person(" P2 ", "TR")));

        verify(repo).replace(100, List.of(11, 90));
        verify(reservations).get(guest, 100);
    }

    @Test
    void rulesRejectBeforeAnyWrite() {
        when(repo.lockReservation(100)).thenReturn(Optional.of(new LockedReservation("CONFIRMED", 1)));
        assertThatThrownBy(() -> service.replace(guest, 100, List.of(person("P1", "TR"), person("P2", "TR"))))
                .extracting("code").isEqualTo("CAPACITY_EXCEEDED");

        when(repo.lockReservation(101)).thenReturn(Optional.of(new LockedReservation("CONFIRMED", 3)));
        assertThatThrownBy(() -> service.replace(guest, 101, List.of(person("P1", "TR"), person("P1", "tr"))))
                .extracting("code").isEqualTo("VALIDATION_ERROR");

        when(repo.lockReservation(102)).thenReturn(Optional.of(new LockedReservation("COMPLETED", 2)));
        assertThatThrownBy(() -> service.replace(guest, 102, List.of(person("P1", "TR"))))
                .extracting("code").isEqualTo("INVALID_STATUS");

        verify(repo, never()).replace(anyInt(), any());
        verify(guests, never()).insertGuest(any(), any(), any(), any(), any(), any(), any(), any());
    }
}
