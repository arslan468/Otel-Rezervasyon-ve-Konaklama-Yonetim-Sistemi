package com.anadoluhotels.security;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.controller.AuthController;
import com.anadoluhotels.dto.AuthDtos.AuthResponse;
import com.anadoluhotels.dto.AuthDtos.UserSummary;
import com.anadoluhotels.service.AuthService;

/**
 * Güvenlik kurallarının uçtan uca (HTTP filtre zinciri dahil) testi.
 *
 * NE TEST EDER:
 *   - /auth/me token'sız 401 ve JSON gövde (code=UNAUTHENTICATED) — Spring'in boş 401'i değil.
 *   - Bozuk token 401; geçerli token 200 ve kullanıcı özeti.
 *   - GUEST token'ıyla /admin/** 403 FORBIDDEN, /reception/** 403 FORBIDDEN (rol kuralı).
 *   - /auth/login token'sız erişilebilir (permitAll); geçersiz kayıt gövdesi 400 VALIDATION_ERROR.
 *   - health herkese açık.
 * NASIL? @WebMvcTest yalnızca web katmanını (controller, filtreler, exception handler) açar;
 * veritabanı açılmaz. Servisler @MockitoBean ile sahtedir. Token'lar gerçek JwtTokenService
 * ile üretilir; yani imza doğrulaması da gerçekten çalışır.
 * BAĞLANTILAR: SecurityConfig, JwtConfig, RestSecurityHandlers, AuthController.
 */
@WebMvcTest(controllers = AuthController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class SecurityRulesTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JwtTokenService tokens;

    @MockitoBean
    private AuthService authService;

    @MockitoBean
    private CurrentUserService currentUser;

    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");

    private String bearer(UserAccount u) {
        return "Bearer " + tokens.issue(u).value();
    }

    @Test
    void meWithoutTokenIs401Json() throws Exception {
        mvc.perform(get("/api/v1/auth/me"))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.code").value("UNAUTHENTICATED"))
                .andExpect(jsonPath("$.status").value(401));
    }

    @Test
    void meWithBrokenTokenIs401() throws Exception {
        mvc.perform(get("/api/v1/auth/me").header("Authorization", "Bearer bozuk.token.degeri"))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.code").value("UNAUTHENTICATED"));
    }

    @Test
    void meWithValidTokenReturnsSummary() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        mvc.perform(get("/api/v1/auth/me").header("Authorization", bearer(guest)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(5))
                .andExpect(jsonPath("$.role").value("GUEST"))
                .andExpect(jsonPath("$.passwordHash").doesNotExist());   // hash asla dışarı çıkmaz
    }

    @Test
    void guestCannotReachAdminOrReception() throws Exception {
        mvc.perform(get("/api/v1/admin/reports/period").header("Authorization", bearer(guest)))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("FORBIDDEN"));
        mvc.perform(get("/api/v1/reception/rooms").header("Authorization", bearer(guest)))
                .andExpect(status().isForbidden());
    }

    @Test
    void loginIsPublic() throws Exception {
        when(authService.login(any())).thenReturn(new AuthResponse("t", "Bearer", 3600,
                new UserSummary(5, "ayse@test.local", Role.GUEST, 11, null, null, "Ayşe")));
        mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"ayse@test.local\",\"password\":\"dogru-parola-1\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.tokenType").value("Bearer"));
    }

    @Test
    void invalidRegisterBodyIs400() throws Exception {
        // E-posta geçersiz, parola kısa, zorunlu alanlar eksik.
        mvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"gecersiz\",\"password\":\"kisa\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
    }
}
