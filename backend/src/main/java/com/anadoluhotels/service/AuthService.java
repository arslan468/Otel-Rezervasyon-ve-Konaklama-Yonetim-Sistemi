package com.anadoluhotels.service;

import java.util.Locale;

import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.AuthDtos.AuthResponse;
import com.anadoluhotels.dto.AuthDtos.LoginRequest;
import com.anadoluhotels.dto.AuthDtos.RegisterRequest;
import com.anadoluhotels.dto.AuthDtos.UserSummary;
import com.anadoluhotels.repository.UserAccountRepository;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.UserAccount;

/**
 * Giriş (login) ve misafir kaydı (register) iş kuralları.
 *
 * GİRİŞ: e-posta normalize edilir (trim + küçük harf) -> kullanıcı bulunur -> BCrypt ile parola
 *   karşılaştırılır -> aktif mi bakılır -> JWT üretilir.
 *   Yanlış e-posta da yanlış parola da AYNI hatayı (401 INVALID_CREDENTIALS) verir: saldırgan
 *   "bu e-posta kayıtlı mı?" bilgisini hata mesajından öğrenemesin (kullanıcı listeleme saldırısı).
 *   Kullanıcı yoksa bile sahte bir BCrypt karşılaştırması yapılır; böylece yanıt süresinden de
 *   "kayıtlı / kayıtsız" ayrımı yapılamaz.
 * KAYIT: misafir (dbo.guests) + kullanıcı (dbo.users, rol GUEST) TEK TRANSACTION'da eklenir
 *   (@Transactional). İkinci INSERT patlarsa ilk INSERT de geri alınır; sahipsiz misafir kalmaz.
 *   Aynı kimlik belgesiyle misafir zaten varsa kayıt reddedilir (409): var olan bir misafir
 *   kaydını, belge numarasını bilen biri kendi hesabına bağlayamaz (sözleşme: misafir tarafı
 *   var olan kaydı sessizce değiştiremez; resepsiyon eşleştirir).
 *
 * BAĞLANTILAR: AuthController, UserAccountRepository, JwtTokenService, JwtConfig.passwordEncoder.
 */
@Service
public class AuthService {


    private final UserAccountRepository users;
    private final PasswordEncoder passwordEncoder;
    private final JwtTokenService tokens;
    /** Kullanıcı bulunamadığında karşılaştırılan hash ("zamanlama" eşitleme); açılışta bir kez üretilir. */
    private final String dummyHash;

    public AuthService(UserAccountRepository users, PasswordEncoder passwordEncoder, JwtTokenService tokens) {
        this.users = users;
        this.passwordEncoder = passwordEncoder;
        this.tokens = tokens;
        this.dummyHash = passwordEncoder.encode("zamanlama-esitleme-parolasi");
    }

    /** Veritabanında e-postalar bu biçimde saklanır (V001 CK_users_email_trimmed + küçük harf kuralı). */
    public static String normalizeEmail(String email) {
        return email == null ? null : email.trim().toLowerCase(Locale.ROOT);
    }

    public AuthResponse login(LoginRequest request) {
        String email = normalizeEmail(request.email());
        UserAccount user = users.findByEmail(email).orElse(null);
        String hash = user != null ? user.passwordHash() : dummyHash;
        boolean passwordOk = passwordEncoder.matches(request.password(), hash);
        if (user == null || !passwordOk) {
            throw new DomainException(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS", "E-posta veya parola hatalı.");
        }
        if (!user.active()) {
            // Parola doğru ama hesap/personel pasif: bu durumda nedenini söylemek güvenli.
            throw new DomainException(HttpStatus.UNAUTHORIZED, "ACCOUNT_DISABLED", "Hesap pasif; otel yönetimiyle iletişime geçin.");
        }
        return toResponse(user);
    }

    @Transactional
    public AuthResponse register(RegisterRequest r) {
        String email = normalizeEmail(r.email());
        String country = r.documentCountry().trim().toUpperCase(Locale.ROOT);   // CK_guests_document_country
        String docNo = r.documentNumber().trim();
        if (users.emailExists(email)) {
            throw DomainException.conflict("EMAIL_TAKEN", "Bu e-posta ile kayıtlı bir hesap var.");
        }
        if (users.guestDocumentExists(r.documentType().name(), country, docNo)) {
            throw DomainException.conflict("GUEST_EXISTS",
                    "Bu kimlik belgesiyle kayıtlı bir misafir var; hesabınızın bağlanması için resepsiyona başvurun.");
        }
        int guestId = users.insertGuest(r.firstName().trim(), r.lastName().trim(), r.documentType().name(), country,
                docNo, r.birthDate(), r.phone().trim(), email);
        int userId = users.insertUser(email, passwordEncoder.encode(r.password()), Role.GUEST, guestId, null);
        UserAccount created = users.findById(userId)
                .orElseThrow(() -> new IllegalStateException("Yeni kullanıcı okunamadı"));
        return toResponse(created);
    }

    private AuthResponse toResponse(UserAccount user) {
        JwtTokenService.IssuedToken token = tokens.issue(user);
        return new AuthResponse(token.value(), "Bearer", token.expiresInSeconds(), UserSummary.from(user));
    }
}
