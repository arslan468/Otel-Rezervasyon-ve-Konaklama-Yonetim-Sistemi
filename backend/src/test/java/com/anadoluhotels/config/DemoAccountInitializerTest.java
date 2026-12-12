package com.anadoluhotels.config;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.repository.UserAccountRepository;
import com.anadoluhotels.repository.UserAccountRepository.HotelStaff;

/**
 * DemoAccountInitializer birim testi (mock repository).
 *
 * NE TEST EDER:
 *   1) DEMO_PASSWORD boş/kısa ise hiçbir hesap açılmaz.
 *   2) Normal durumda: yönetici (ADMIN, staff bağlı), her otel için resepsiyon (RECEPTION) ve
 *      demo misafir (GUEST, guest bağlı) hesabı açılır; rol-bağlantı eşleşmesi V001
 *      CK_users_role_link ile uyumlu (personelde guestId null, misafirde staffId null).
 *   3) Zaten var olan e-posta atlanır (idempotent).
 * BAĞLANTILAR: DemoAccountInitializer, UserAccountRepository.
 */
class DemoAccountInitializerTest {

    private final UserAccountRepository repo = mock(UserAccountRepository.class);
    private final Clock clock = Clock.fixed(Instant.parse("2026-12-12T07:00:00Z"), ZoneOffset.UTC);

    private DemoAccountInitializer init(String password) {
        return new DemoAccountInitializer(repo, new BCryptPasswordEncoder(4), clock, password);
    }

    @Test
    void blankPasswordCreatesNothing() {
        init("").run(null);
        init("kisa").run(null);
        verify(repo, never()).insertUser(anyString(), anyString(), any(), any(), any());
    }

    @Test
    void createsAdminReceptionAndGuest() {
        when(repo.freeOrNewManagerStaff(any())).thenReturn(1);
        when(repo.firstFreeReceptionPerHotel()).thenReturn(List.of(new HotelStaff("IST", 2), new HotelStaff("ANK", 7)));
        when(repo.guestWithoutUserByEmail("misafirist1@ornek.local")).thenReturn(Optional.of(55));

        init("sunum-parolasi-2026").run(null);

        verify(repo).insertUser(eq("yonetici@anadoluhotels.local"), anyString(), eq(Role.ADMIN), isNull(), eq(1));
        verify(repo).insertUser(eq("resepsiyon.ist@anadoluhotels.local"), anyString(), eq(Role.RECEPTION), isNull(), eq(2));
        verify(repo).insertUser(eq("resepsiyon.ank@anadoluhotels.local"), anyString(), eq(Role.RECEPTION), isNull(), eq(7));
        verify(repo).insertUser(eq("misafir@anadoluhotels.local"), anyString(), eq(Role.GUEST), eq(55), isNull());
    }

    @Test
    void existingAccountsAreSkipped() {
        when(repo.emailExists("yonetici@anadoluhotels.local")).thenReturn(true);
        when(repo.emailExists("misafir@anadoluhotels.local")).thenReturn(true);
        when(repo.firstFreeReceptionPerHotel()).thenReturn(List.of());

        init("sunum-parolasi-2026").run(null);

        verify(repo, never()).freeOrNewManagerStaff(any());
        verify(repo, never()).insertUser(anyString(), anyString(), any(), any(), any());
    }
}
