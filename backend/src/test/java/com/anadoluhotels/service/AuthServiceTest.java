package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.LocalDate;
import java.util.Base64;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;

import com.anadoluhotels.common.DomainEnums.DocumentType;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.AuthDtos.AuthResponse;
import com.anadoluhotels.dto.AuthDtos.LoginRequest;
import com.anadoluhotels.dto.AuthDtos.RegisterRequest;
import com.anadoluhotels.repository.UserAccountRepository;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.UserAccount;

/**
 * AuthService birim testi: veritabanı yerine Mockito ile sahte (mock) repository.
 *
 * NE TEST EDER:
 *   Giriş: doğru parola -> token + kullanıcı özeti; yanlış parola ve kayıtsız e-posta AYNI hata
 *          (401 INVALID_CREDENTIALS, kullanıcı listeleme engeli); pasif hesap 401 ACCOUNT_DISABLED;
 *          e-posta büyük harf/boşlukla yazılsa da bulunur (normalize).
 *   Kayıt: e-posta veya kimlik belgesi zaten varsa 409 ve HİÇBİR satır eklenmez; başarılıda rol
 *          GUEST, e-posta küçük harf, parola düz değil BCrypt hash'i olarak yazılır.
 * NEDEN BCrypt maliyeti 4? Testi hızlandırmak için (üretimde 10). Algoritma aynı.
 * BAĞLANTILAR: AuthService, UserAccountRepository, JwtTokenService.
 */
class AuthServiceTest {

    private final UserAccountRepository repo = mock(UserAccountRepository.class);
    private final BCryptPasswordEncoder encoder = new BCryptPasswordEncoder(4);
    private final JwtConfig jwtConfig = new JwtConfig();
    private final JwtTokenService tokens = new JwtTokenService(
            jwtConfig.jwtEncoder(jwtConfig.jwtSecretKey(Base64.getEncoder().encodeToString(new byte[32]))),
            Clock.systemUTC(), 60, "anadolu-hotels");
    private final AuthService service = new AuthService(repo, encoder, tokens);

    private UserAccount guest(boolean active) {
        return new UserAccount(5, "ayse@test.local", encoder.encode("dogru-parola-1"), Role.GUEST, active, 11, null, null, "Ayşe Yılmaz");
    }

    @Test
    void loginSucceedsWithNormalizedEmail() {
        when(repo.findByEmail("ayse@test.local")).thenReturn(Optional.of(guest(true)));

        AuthResponse response = service.login(new LoginRequest("  Ayse@Test.LOCAL ", "dogru-parola-1"));

        assertThat(response.tokenType()).isEqualTo("Bearer");
        assertThat(response.expiresIn()).isEqualTo(3600);
        assertThat(response.accessToken()).isNotBlank();
        assertThat(response.user().role()).isEqualTo(Role.GUEST);
        assertThat(response.user().guestId()).isEqualTo(11);
    }

    @Test
    void wrongPasswordAndUnknownEmailGiveSameError() {
        when(repo.findByEmail("ayse@test.local")).thenReturn(Optional.of(guest(true)));
        when(repo.findByEmail("yok@test.local")).thenReturn(Optional.empty());

        DomainException wrong = (DomainException) catchThrowable(() -> service.login(new LoginRequest("ayse@test.local", "yanlis-parola")));
        DomainException unknown = (DomainException) catchThrowable(() -> service.login(new LoginRequest("yok@test.local", "herhangi-bir")));

        assertThat(wrong.getStatus()).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(wrong.getCode()).isEqualTo("INVALID_CREDENTIALS");
        assertThat(unknown.getCode()).isEqualTo(wrong.getCode());          // aynı kod
        assertThat(unknown.getMessage()).isEqualTo(wrong.getMessage());    // aynı mesaj
    }

    @Test
    void disabledAccountIsRejected() {
        when(repo.findByEmail("ayse@test.local")).thenReturn(Optional.of(guest(false)));
        assertThatThrownBy(() -> service.login(new LoginRequest("ayse@test.local", "dogru-parola-1")))
                .isInstanceOf(DomainException.class)
                .hasFieldOrPropertyWithValue("code", "ACCOUNT_DISABLED");
    }

    private RegisterRequest register(String email) {
        return new RegisterRequest("Ali", "Kaya", DocumentType.NATIONAL_ID, "tr", "12345678901",
                LocalDate.of(1990, 5, 1), "+90 555 000 0000", email, "guclu-parola-1");
    }

    @Test
    void registerRejectsTakenEmailWithoutInserting() {
        when(repo.emailExists("ali@test.local")).thenReturn(true);
        assertThatThrownBy(() -> service.register(register("Ali@Test.local")))
                .hasFieldOrPropertyWithValue("code", "EMAIL_TAKEN");
        verify(repo, never()).insertGuest(anyString(), anyString(), anyString(), anyString(), anyString(), any(), any(), any());
    }

    @Test
    void registerRejectsExistingGuestDocument() {
        when(repo.guestDocumentExists("NATIONAL_ID", "TR", "12345678901")).thenReturn(true);
        assertThatThrownBy(() -> service.register(register("ali@test.local")))
                .hasFieldOrPropertyWithValue("code", "GUEST_EXISTS");
        verify(repo, never()).insertUser(anyString(), anyString(), any(), any(), any());
    }

    @Test
    void registerCreatesGuestUserWithHashedPassword() {
        when(repo.insertGuest(eq("Ali"), eq("Kaya"), eq("NATIONAL_ID"), eq("TR"), eq("12345678901"), any(), any(), eq("ali@test.local")))
                .thenReturn(42);
        when(repo.insertUser(eq("ali@test.local"), anyString(), eq(Role.GUEST), eq(42), isNull())).thenReturn(9);
        when(repo.findById(9)).thenReturn(Optional.of(
                new UserAccount(9, "ali@test.local", "h", Role.GUEST, true, 42, null, null, "Ali Kaya")));

        AuthResponse response = service.register(register(" ALI@test.local"));

        ArgumentCaptor<String> hash = ArgumentCaptor.forClass(String.class);
        verify(repo).insertUser(eq("ali@test.local"), hash.capture(), eq(Role.GUEST), eq(42), isNull());
        assertThat(hash.getValue()).isNotEqualTo("guclu-parola-1").startsWith("$2");   // BCrypt hash'i
        assertThat(encoder.matches("guclu-parola-1", hash.getValue())).isTrue();
        assertThat(response.user().id()).isEqualTo(9);
    }

    private static Throwable catchThrowable(Runnable r) {
        try {
            r.run();
            return null;
        } catch (Throwable t) {
            return t;
        }
    }
}
