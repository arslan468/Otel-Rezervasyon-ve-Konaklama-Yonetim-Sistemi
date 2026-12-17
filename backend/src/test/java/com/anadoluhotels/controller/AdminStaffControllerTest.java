package com.anadoluhotels.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.anadoluhotels.common.DomainEnums.JobTitle;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.dto.AuditDtos.AuditLogResponse;
import com.anadoluhotels.dto.StaffDtos.StaffResponse;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;
import com.anadoluhotels.security.UserAccount;
import com.anadoluhotels.service.AuditService;
import com.anadoluhotels.service.StaffService;

/**
 * AdminStaffController web katmanı testi.
 *
 * NE TEST EDER:
 *   - Misafir token'ı personel listesine 403.
 *   - Hesap açma 201; zayıf parola (10 karakterden kısa) 400; yanıtta parola alanı yok.
 *   - İşlem geçmişi sayfalı yanıt biçimi (oldValues JSON metni, kaynak, e-posta).
 * BAĞLANTILAR: AdminStaffController, SecurityConfig, GlobalExceptionHandler.
 */
@WebMvcTest(controllers = AdminStaffController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class AdminStaffControllerTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JwtTokenService tokens;

    @MockitoBean
    private StaffService staff;

    @MockitoBean
    private AuditService audit;

    @MockitoBean
    private CurrentUserService currentUser;

    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");
    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");

    private String bearer(UserAccount u) {
        return "Bearer " + tokens.issue(u).value();
    }

    @Test
    void guestIsForbidden() throws Exception {
        mvc.perform(get("/api/v1/admin/staff").header("Authorization", bearer(guest)))
                .andExpect(status().isForbidden());
    }

    @Test
    void createAccount() throws Exception {
        when(currentUser.require()).thenReturn(admin);
        when(staff.createAccount(eq(20), any())).thenReturn(new StaffResponse(20, 1, "Ali", "Kaya", JobTitle.RECEPTION,
                null, LocalDate.of(2026, 1, 1), true, "00000000000007D2", 60, "ali@test.local"));
        mvc.perform(post("/api/v1/admin/staff/20/account").header("Authorization", bearer(admin))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"ali@test.local\",\"password\":\"guclu-parola-123\"}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.accountEmail").value("ali@test.local"))
                .andExpect(jsonPath("$.isActive").value(true))
                .andExpect(jsonPath("$.password").doesNotExist());
        mvc.perform(post("/api/v1/admin/staff/20/account").header("Authorization", bearer(admin))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"ali@test.local\",\"password\":\"kisa\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void auditLogPage() throws Exception {
        when(currentUser.require()).thenReturn(admin);
        when(audit.search(eq("reservations"), eq(101), isNull(), isNull(), isNull(), eq(0), eq(50))).thenReturn(
                new PageResponse<>(List.of(new AuditLogResponse(900, "reservations", 101, "UPDATE",
                        "{\"status\":\"PENDING\"}", "{\"status\":\"CONFIRMED\"}", 5, "ayse@test.local", "API",
                        Instant.parse("2026-12-13T08:00:00Z"))), 0, 50, 1));
        mvc.perform(get("/api/v1/admin/audit-logs").param("tableName", "reservations").param("recordId", "101")
                        .header("Authorization", bearer(admin)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items[0].newValues").value("{\"status\":\"CONFIRMED\"}"))
                .andExpect(jsonPath("$.items[0].source").value("API"))
                .andExpect(jsonPath("$.totalElements").value(1));
    }

    // DELETE /admin/staff/{id}: 204; hesabı olan personel 409 IN_USE (StaffService -> FK 547).
    @Test
    void deleteStaff() throws Exception {
        when(currentUser.require()).thenReturn(admin);
        mvc.perform(delete("/api/v1/admin/staff/21").param("version", "00000000000007D1").header("Authorization", bearer(admin)))
                .andExpect(status().isNoContent());
        verify(staff).delete(admin, 21, "00000000000007D1");

        doThrow(DomainException.conflict("IN_USE", "Bu kayıt kullanıldığı için silinemez."))
                .when(staff).delete(admin, 20, "00000000000007D1");
        mvc.perform(delete("/api/v1/admin/staff/20").param("version", "00000000000007D1").header("Authorization", bearer(admin)))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("IN_USE"));
    }
}
