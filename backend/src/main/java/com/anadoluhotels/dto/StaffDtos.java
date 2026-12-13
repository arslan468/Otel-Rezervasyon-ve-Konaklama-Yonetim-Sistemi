package com.anadoluhotels.dto;

import java.time.LocalDate;

import com.anadoluhotels.common.DomainEnums.JobTitle;
import com.fasterxml.jackson.annotation.JsonProperty;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.PastOrPresent;
import jakarta.validation.constraints.Size;

/**
 * Personel yönetimi istek/yanıt kayıtları (sözleşme 9.3 StaffRequest / StaffResponse).
 *
 * İKİ AYRI KAVRAM: "personel" (dbo.staff: kim, hangi otel, hangi görev) ve "giriş hesabı"
 * (dbo.users: e-posta + parola + rol). Her personelin hesabı olmak zorunda değil; kat görevlileri
 * sisteme giriş yapmaz, yalnızca temizlik işine atanır.
 *   - Rol görevden türetilir: RECEPTION -> RECEPTION rolü, MANAGER -> ADMIN rolü. HOUSEKEEPING'e
 *     hesap açılmaz (CreateStaffAccountRequest 400).
 *   - Personel pasifleştirilince (isActive=false) hesabı da GİRİŞ YAPAMAZ: CurrentUserService her
 *     istekte staff.is_active'e bakar (UserAccountRepository sorgusu).
 *
 * BAĞLANTILAR: AdminStaffController, StaffService, StaffRepository, V001 staff / users.
 */
public final class StaffDtos {

    private StaffDtos() {
    }

    /** hotelId: MANAGER için boş (tüm zincir), diğer görevlerde zorunlu (CK_staff_hotel_required). */
    public record StaffRequest(
            Integer hotelId,
            @NotBlank @Size(max = 80) String firstName,
            @NotBlank @Size(max = 80) String lastName,
            @NotNull JobTitle jobTitle,
            @Size(max = 25) String phone,
            @NotNull @PastOrPresent LocalDate hireDate,
            @NotNull Boolean isActive,
            String version) {
    }

    /** accountEmail: bağlı giriş hesabı varsa e-postası, yoksa null (ekranda "Hesap aç" düğmesi). */
    public record StaffResponse(int id, Integer hotelId, String firstName, String lastName, JobTitle jobTitle,
                                String phone, LocalDate hireDate, @JsonProperty("isActive") boolean isActive,
                                String version, Integer userId, String accountEmail) {
    }

    /** Parola kuralı kayıt (RegisterRequest) ile aynı: 10–72 yazdırılabilir ASCII (BCrypt 72 bayt sınırı). */
    public record CreateStaffAccountRequest(
            @NotBlank @Email @Size(max = 254) String email,
            @NotNull @Pattern(regexp = "[\\x20-\\x7E]{10,72}", message = "Parola 10–72 karakter (Türkçe harf hariç) olmalı")
            String password) {
    }
}
