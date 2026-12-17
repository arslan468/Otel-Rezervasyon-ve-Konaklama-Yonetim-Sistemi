package com.anadoluhotels.service;

import java.util.List;

import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.anadoluhotels.common.DomainEnums.JobTitle;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.StaffDtos.CreateStaffAccountRequest;
import com.anadoluhotels.dto.StaffDtos.StaffRequest;
import com.anadoluhotels.dto.StaffDtos.StaffResponse;
import com.anadoluhotels.repository.AdminCatalogRepository;
import com.anadoluhotels.repository.StaffRepository;
import com.anadoluhotels.repository.UserAccountRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * Personel yönetimi ve personel giriş hesabı açma (yalnızca ADMIN; /api/v1/admin/**).
 *
 * KURALLAR:
 *   - MANAGER dışındaki görevlerde otel zorunlu (CK_staff_hotel_required ile aynı; Java'da erken 400).
 *   - Güncellemede version zorunlu; çakışmada 409 VERSION_CONFLICT (katalogla aynı kalıp).
 *   - Hesap açma: görev -> rol (RECEPTION -> RECEPTION, MANAGER -> ADMIN); kat görevlisine hesap yok.
 *     Personelin zaten hesabı varsa 409 ACCOUNT_EXISTS (UX_users_staff da engeller), e-posta
 *     kullanılıyorsa 409 EMAIL_TAKEN. Parola BCrypt ile özetlenir; düz parola hiçbir yere yazılmaz.
 *   - Kendi hesabını pasifleştirme koruması: yönetici kendi personel kaydını isActive=false yaparsa
 *     sisteme kimse yönetici olarak giremeyebilir -> 400. Aynı koruma silmede de var.
 *   - Silme (DELETE /admin/staff/{id}?version=): yalnız hiçbir işe karışmamış personel silinir
 *     (ör. yanlış girilen kayıt). Hesabı, check-in kaydı veya temizlik işi varsa FK engeller,
 *     409 IN_USE döner; o personel pasifleştirilir. SQL tarafı AdminCatalogRepository.delete ile ortak.
 *
 * BAĞLANTILAR: AdminStaffController, StaffRepository, UserAccountRepository (insertUser, emailExists),
 * JwtConfig.passwordEncoder (BCrypt), StaffServiceTest.
 */
@Service
public class StaffService {

    private final StaffRepository staff;
    private final UserAccountRepository users;
    private final PasswordEncoder passwordEncoder;
    // Silme SQL'i (DELETE + row_version + 547 -> IN_USE) katalogla ortak; kod tekrarı olmasın diye.
    private final AdminCatalogRepository catalog;

    public StaffService(StaffRepository staff, UserAccountRepository users, PasswordEncoder passwordEncoder,
                        AdminCatalogRepository catalog) {
        this.staff = staff;
        this.users = users;
        this.passwordEncoder = passwordEncoder;
        this.catalog = catalog;
    }

    public List<StaffResponse> list(Integer hotelId, JobTitle jobTitle) {
        return staff.list(hotelId, jobTitle);
    }

    public StaffResponse create(UserAccount actor, StaffRequest r) {
        checkHotel(r);
        return staff.find(staff.insert(actor.id(), r)).orElseThrow(() -> DomainException.notFound("Personel bulunamadı."));
    }

    public StaffResponse update(UserAccount actor, int id, StaffRequest r) {
        if (r.version() == null || r.version().isBlank()) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Güncellemede version alanı zorunludur.");
        }
        checkHotel(r);
        if (actor.staffId() != null && actor.staffId() == id && !r.isActive()) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Kendi personel kaydınızı pasifleştiremezsiniz.");
        }
        int changed = staff.update(actor.id(), id, r);
        StaffResponse now = staff.find(id).orElseThrow(() -> DomainException.notFound("Personel bulunamadı."));
        if (changed == 0) {
            throw DomainException.conflict("VERSION_CONFLICT",
                    "Personel kaydı siz düzenlerken değiştirildi; sayfayı yenileyip tekrar deneyin.");
        }
        return now;
    }

    /**
     * Personeli siler. Sıra: version zorunlu -> kendi kaydını silemez -> DELETE.
     * 0 satır: kayıt yoksa 404, varsa arada değişmiş demektir (409 VERSION_CONFLICT).
     */
    public void delete(UserAccount actor, int id, String version) {
        if (version == null || version.isBlank()) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Silmede version parametresi zorunludur.");
        }
        if (actor.staffId() != null && actor.staffId() == id) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Kendi personel kaydınızı silemezsiniz.");
        }
        if (catalog.delete(actor.id(), AdminCatalogRepository.Deletable.STAFF, id, version) == 0) {
            staff.find(id).orElseThrow(() -> DomainException.notFound("Personel bulunamadı."));
            throw DomainException.conflict("VERSION_CONFLICT",
                    "Personel kaydı siz işlem yaparken değiştirildi; sayfayı yenileyip tekrar deneyin.");
        }
    }

    /** Hesap açma: kontroller + users INSERT tek transaction'da (yarışta UNIQUE yine son güvence). */
    @Transactional
    public StaffResponse createAccount(int staffId, CreateStaffAccountRequest req) {
        StaffResponse s = staff.find(staffId).orElseThrow(() -> DomainException.notFound("Personel bulunamadı."));
        Role role = roleFor(s.jobTitle());
        if (s.userId() != null) {
            throw DomainException.conflict("ACCOUNT_EXISTS", "Bu personelin zaten bir giriş hesabı var.");
        }
        if (!s.isActive()) {
            throw DomainException.conflict("INVALID_STATUS", "Pasif personele hesap açılamaz.");
        }
        String email = AuthService.normalizeEmail(req.email());   // girişle aynı normalleştirme (trim + küçük harf)
        if (users.emailExists(email)) {
            throw DomainException.conflict("EMAIL_TAKEN", "Bu e-posta ile kayıtlı bir hesap zaten var.");
        }
        users.insertUser(email, passwordEncoder.encode(req.password()), role, null, staffId);
        return staff.find(staffId).orElseThrow(() -> DomainException.notFound("Personel bulunamadı."));
    }

    /** Görev -> rol eşlemesi. Paket içi: testte denenir. */
    static Role roleFor(JobTitle jobTitle) {
        return switch (jobTitle) {
            case RECEPTION -> Role.RECEPTION;
            case MANAGER -> Role.ADMIN;
            case HOUSEKEEPING -> throw DomainException.badRequest("VALIDATION_ERROR",
                    "Kat görevlileri sisteme giriş yapmaz; hesap açılamaz.");
        };
    }

    private static void checkHotel(StaffRequest r) {
        if (r.jobTitle() != JobTitle.MANAGER && r.hotelId() == null) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Resepsiyon ve kat görevlisi için otel seçilmelidir.");
        }
    }
}
