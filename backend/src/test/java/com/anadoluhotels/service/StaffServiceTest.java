package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.LocalDate;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.springframework.security.crypto.password.PasswordEncoder;

import com.anadoluhotels.common.DomainEnums.JobTitle;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.dto.StaffDtos.CreateStaffAccountRequest;
import com.anadoluhotels.dto.StaffDtos.StaffRequest;
import com.anadoluhotels.dto.StaffDtos.StaffResponse;
import com.anadoluhotels.repository.AdminCatalogRepository;
import com.anadoluhotels.repository.StaffRepository;
import com.anadoluhotels.repository.UserAccountRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * StaffService birim testi.
 *
 * NE TEST EDER:
 *   - Görev -> rol: RECEPTION -> RECEPTION, MANAGER -> ADMIN, HOUSEKEEPING -> hesap yok (400).
 *   - Hesap açma: e-posta normalize edilir, parola BCrypt özetiyle yazılır (düz parola DEĞİL);
 *     mevcut hesap 409 ACCOUNT_EXISTS, kayıtlı e-posta 409 EMAIL_TAKEN.
 *   - Resepsiyon için otel zorunlu; yönetici kendi kaydını pasifleştiremez.
 * BAĞLANTILAR: StaffService, StaffRepository, UserAccountRepository.insertUser.
 */
class StaffServiceTest {

    private final StaffRepository repo = mock(StaffRepository.class);
    private final UserAccountRepository users = mock(UserAccountRepository.class);
    private final PasswordEncoder encoder = mock(PasswordEncoder.class);
    private final AdminCatalogRepository catalog = mock(AdminCatalogRepository.class);
    private final StaffService service = new StaffService(repo, users, encoder, catalog);
    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");

    private StaffResponse staff(JobTitle job, Integer userId, boolean active) {
        return new StaffResponse(20, 1, "Ali", "Kaya", job, null, LocalDate.of(2026, 1, 1), active, "00000000000007D1",
                userId, userId == null ? null : "ali@test.local");
    }

    @Test
    void roleFollowsJobTitle() {
        assertThat(StaffService.roleFor(JobTitle.RECEPTION)).isEqualTo(Role.RECEPTION);
        assertThat(StaffService.roleFor(JobTitle.MANAGER)).isEqualTo(Role.ADMIN);
        assertThatThrownBy(() -> StaffService.roleFor(JobTitle.HOUSEKEEPING)).extracting("code").isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void accountIsCreatedWithHashNotPlainPassword() {
        when(repo.find(20)).thenReturn(Optional.of(staff(JobTitle.RECEPTION, null, true)));
        when(encoder.encode("guclu-parola-123")).thenReturn("$2a$10$hash");
        service.createAccount(20, new CreateStaffAccountRequest("  Ali@Test.Local ", "guclu-parola-123"));
        verify(users).insertUser("ali@test.local", "$2a$10$hash", Role.RECEPTION, null, 20);
    }

    @Test
    void accountConflicts() {
        when(repo.find(21)).thenReturn(Optional.of(staff(JobTitle.RECEPTION, 50, true)));
        assertThatThrownBy(() -> service.createAccount(21, new CreateStaffAccountRequest("a@test.local", "guclu-parola-123")))
                .extracting("code").isEqualTo("ACCOUNT_EXISTS");

        when(repo.find(22)).thenReturn(Optional.of(staff(JobTitle.RECEPTION, null, true)));
        when(users.emailExists("var@test.local")).thenReturn(true);
        assertThatThrownBy(() -> service.createAccount(22, new CreateStaffAccountRequest("var@test.local", "guclu-parola-123")))
                .extracting("code").isEqualTo("EMAIL_TAKEN");
        verify(users, never()).insertUser(any(), any(), any(), any(), any());
    }

    @Test
    void hotelRequiredAndSelfDeactivationBlocked() {
        StaffRequest noHotel = new StaffRequest(null, "Ali", "Kaya", JobTitle.RECEPTION, null, LocalDate.of(2026, 1, 1),
                true, null);
        assertThatThrownBy(() -> service.create(admin, noHotel)).extracting("code").isEqualTo("VALIDATION_ERROR");

        StaffRequest selfOff = new StaffRequest(null, "Yönetici", "Bey", JobTitle.MANAGER, null, LocalDate.of(2025, 1, 1),
                false, "00000000000007D1");
        assertThatThrownBy(() -> service.update(admin, 1, selfOff)).extracting("code").isEqualTo("VALIDATION_ERROR");
        verify(repo, never()).update(anyInt(), anyInt(), any());
    }

    // Silme: kendi kaydı 400; 0 satır + kayıt var -> 409 VERSION_CONFLICT; 0 satır + kayıt yok -> 404.
    @Test
    void deleteRules() {
        UserAccount self = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 20, 1, "Yönetici");
        assertThatThrownBy(() -> service.delete(self, 20, "00000000000007D1")).extracting("code").isEqualTo("VALIDATION_ERROR");
        assertThatThrownBy(() -> service.delete(admin, 20, " ")).extracting("code").isEqualTo("VALIDATION_ERROR");

        when(catalog.delete(9, AdminCatalogRepository.Deletable.STAFF, 20, "00000000000007D1")).thenReturn(0);
        when(repo.find(20)).thenReturn(Optional.of(staff(JobTitle.RECEPTION, null, true)));
        assertThatThrownBy(() -> service.delete(admin, 20, "00000000000007D1")).extracting("code").isEqualTo("VERSION_CONFLICT");
        when(repo.find(20)).thenReturn(Optional.empty());
        assertThatThrownBy(() -> service.delete(admin, 20, "00000000000007D1")).extracting("code").isEqualTo("NOT_FOUND");

        when(catalog.delete(9, AdminCatalogRepository.Deletable.STAFF, 20, "00000000000007D1")).thenReturn(1);
        service.delete(admin, 20, "00000000000007D1");   // hata yok = silindi
    }
}
