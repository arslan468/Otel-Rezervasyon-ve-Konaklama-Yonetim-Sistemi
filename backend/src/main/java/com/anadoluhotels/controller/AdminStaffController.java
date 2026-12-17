package com.anadoluhotels.controller;

import java.time.LocalDate;
import java.util.List;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.common.DomainEnums.JobTitle;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.dto.AuditDtos.AuditLogResponse;
import com.anadoluhotels.dto.StaffDtos.CreateStaffAccountRequest;
import com.anadoluhotels.dto.StaffDtos.StaffRequest;
import com.anadoluhotels.dto.StaffDtos.StaffResponse;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.AuditService;
import com.anadoluhotels.service.StaffService;

import jakarta.validation.Valid;

/**
 * Yönetici: personel ve işlem geçmişi uçları (/api/v1/admin/** yalnızca ADMIN).
 *
 *   GET  /admin/staff?hotelId=&jobTitle=       : personel listesi (bağlı hesap e-postasıyla)
 *   POST /admin/staff                          : 201 yeni personel
 *   PUT  /admin/staff/{id}                     : güncelle / pasifleştir (version zorunlu)
 *   DELETE /admin/staff/{id}?version=          : 204; hesabı/işlemi olan personel 409 IN_USE
 *   POST /admin/staff/{id}/account             : 201 giriş hesabı aç {email, password}
 *   GET  /admin/audit-logs?tableName=&recordId=&actorUserId=&fromDate=&toDate=&page=&size=
 *                                              : işlem geçmişi, en yeni önce, sayfalı
 *
 * Parola yanıtta ASLA dönmez (StaffResponse'ta yok). Hesap açıldıktan sonra personel kendi
 * parolasıyla /auth/login yapar.
 * BAĞLANTILAR: StaffService, AuditService, SecurityConfig, AdminStaffControllerTest.
 */
@RestController
@RequestMapping("/api/v1/admin")
public class AdminStaffController {

    private final StaffService staff;
    private final AuditService audit;
    private final CurrentUserService currentUser;

    public AdminStaffController(StaffService staff, AuditService audit, CurrentUserService currentUser) {
        this.staff = staff;
        this.audit = audit;
        this.currentUser = currentUser;
    }

    @GetMapping("/staff")
    public List<StaffResponse> list(@RequestParam(required = false) Integer hotelId,
                                    @RequestParam(required = false) JobTitle jobTitle) {
        return staff.list(hotelId, jobTitle);
    }

    @PostMapping("/staff")
    @ResponseStatus(HttpStatus.CREATED)
    public StaffResponse create(@Valid @RequestBody StaffRequest request) {
        return staff.create(currentUser.require(), request);
    }

    @PutMapping("/staff/{id}")
    public StaffResponse update(@PathVariable int id, @Valid @RequestBody StaffRequest request) {
        return staff.update(currentUser.require(), id, request);
    }

    // Ödevin "personel verilerini ... silebilecek" maddesi. version sorguda gelir (DELETE gövdesiz).
    @DeleteMapping("/staff/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable int id, @RequestParam String version) {
        staff.delete(currentUser.require(), id, version);
    }

    @PostMapping("/staff/{id}/account")
    @ResponseStatus(HttpStatus.CREATED)
    public StaffResponse createAccount(@PathVariable int id, @Valid @RequestBody CreateStaffAccountRequest request) {
        currentUser.require();   // oturum hâlâ geçerli ve yönetici aktif mi (pasifleştirilmiş yönetici hesap açamasın)
        return staff.createAccount(id, request);
    }

    @GetMapping("/audit-logs")
    public PageResponse<AuditLogResponse> auditLogs(
            @RequestParam(required = false) String tableName,
            @RequestParam(required = false) Integer recordId,
            @RequestParam(required = false) Integer actorUserId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fromDate,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate toDate,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "50") int size) {
        currentUser.require();
        return audit.search(tableName, recordId, actorUserId, fromDate, toDate, page, size);
    }
}
