package com.anadoluhotels.dto;

import java.time.LocalDate;

import com.anadoluhotels.common.DomainEnums.DocumentType;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.security.UserAccount;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Past;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * Kimlik doğrulama uç noktalarının istek/yanıt nesneleri (docs/project-contract.md bölüm 9.3).
 *
 * NEDEN record? Değişmez veri taşıyıcı; Jackson JSON <-> record dönüşümünü alan adlarından yapar
 * (camelCase). JPA entity'leri ASLA yanıt olarak dönmez; burada yalnızca istemcinin görmesi
 * gereken alanlar var (ör. passwordHash yok).
 * Doğrulama annotation'ları (@NotBlank, @Size ...) controller'daki @Valid ile çalışır; hata
 * GlobalExceptionHandler'da 400 VALIDATION_ERROR + alan listesi olarak döner.
 * Alanların uzunlukları V001'deki sütun boyutlarıyla aynıdır (ör. first_name nvarchar(80)).
 */
public final class AuthDtos {

    private AuthDtos() {
    }

    /** POST /api/v1/auth/login */
    public record LoginRequest(
            @NotBlank @Email @Size(max = 254) String email,
            @NotBlank @Size(max = 72) String password) {
    }

    /**
     * POST /api/v1/auth/register — misafir kaydı. Rol alanı YOK: herkese açık kayıt her zaman
     * GUEST olur; istemci gövdeye "role":"ADMIN" yazsa bile record'da böyle bir alan olmadığı için
     * dikkate alınmaz (yetki yükseltme engeli).
     * Parola: 10..72 yazdırılabilir ASCII. 72 sınırı BCrypt'in yalnızca ilk 72 baytı kullanmasından.
     */
    public record RegisterRequest(
            @NotBlank @Size(max = 80) String firstName,
            @NotBlank @Size(max = 80) String lastName,
            @NotNull DocumentType documentType,
            @NotBlank @Pattern(regexp = "[A-Za-z]{2}", message = "İki harfli ülke kodu olmalı (ör. TR)") String documentCountry,
            @NotBlank @Size(max = 30) String documentNumber,
            @NotNull @Past LocalDate birthDate,
            @NotBlank @Size(max = 25) String phone,
            @NotBlank @Email @Size(max = 254) String email,
            @NotNull @Pattern(regexp = "[\\x20-\\x7E]{10,72}", message = "Parola 10–72 karakter (Türkçe harf hariç) olmalı")
            String password) {
    }

    /** Giriş/kayıt yanıtı. tokenType her zaman "Bearer"; expiresIn saniye (3600). */
    public record AuthResponse(String accessToken, String tokenType, long expiresIn, UserSummary user) {
    }

    /** GET /api/v1/auth/me ve AuthResponse.user. hotelId: personelin oteli (genel müdürde null). */
    public record UserSummary(Integer id, String email, Role role, Integer guestId, Integer staffId,
                              Integer hotelId, String displayName) {

        public static UserSummary from(UserAccount u) {
            return new UserSummary(u.id(), u.email(), u.role(), u.guestId(), u.staffId(), u.hotelId(), u.displayName());
        }
    }
}
