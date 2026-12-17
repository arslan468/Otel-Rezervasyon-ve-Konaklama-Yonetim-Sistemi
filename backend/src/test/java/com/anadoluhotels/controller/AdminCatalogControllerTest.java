package com.anadoluhotels.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.dto.AdminCatalogDtos.HotelResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomTypeResponse;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;
import com.anadoluhotels.security.UserAccount;
import com.anadoluhotels.service.AdminCatalogService;

/**
 * AdminCatalogController web katmanı testi.
 *
 * NE TEST EDER:
 *   - Resepsiyon token'ı katalog yönetimine 403.
 *   - Liste JSON'unda pasif kayıt ve alan adı tam "isActive" (Jackson "active" yapmasın), version dolu.
 *   - POST 201; geçersiz gövde (küçük harfli otel kodu, oda tipi kodu listede değil, negatif fiyat) 400.
 *   - Sürüm çakışması 409 VERSION_CONFLICT olarak iletilir.
 * BAĞLANTILAR: AdminCatalogController, SecurityConfig (/admin/** ADMIN), GlobalExceptionHandler.
 */
@WebMvcTest(controllers = AdminCatalogController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class AdminCatalogControllerTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JwtTokenService tokens;

    @MockitoBean
    private AdminCatalogService catalog;

    @MockitoBean
    private CurrentUserService currentUser;

    private final UserAccount admin = new UserAccount(9, "y@test.local", "h", Role.ADMIN, true, null, 1, null, "Yönetici");
    private final UserAccount staff = new UserAccount(7, "r@test.local", "h", Role.RECEPTION, true, null, 3, 1, "Resepsiyon");

    private static final String HOTEL = "{\"code\":\"IZM\",\"name\":\"Anadolu İzmir\",\"city\":\"İzmir\",\"address\":\"Kordon 1\","
            + "\"phone\":\"0232\",\"contactEmail\":\"izmir@test.local\",\"description\":\"Deniz\",\"isActive\":true}";

    private String bearer(UserAccount u) {
        return "Bearer " + tokens.issue(u).value();
    }

    @Test
    void receptionIsForbidden() throws Exception {
        mvc.perform(get("/api/v1/admin/hotels").header("Authorization", bearer(staff)))
                .andExpect(status().isForbidden());
    }

    @Test
    void listShowsInactiveAndVersion() throws Exception {
        when(catalog.hotels()).thenReturn(List.of(new HotelResponse(4, "CNK", "Anadolu Çanakkale", "Çanakkale", "a", "p",
                "e@test.local", "d", false, "00000000000007D1")));
        mvc.perform(get("/api/v1/admin/hotels").header("Authorization", bearer(admin)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].isActive").value(false))
                .andExpect(jsonPath("$[0].active").doesNotExist())
                .andExpect(jsonPath("$[0].version").value("00000000000007D1"));
    }

    @Test
    void createAndValidation() throws Exception {
        when(currentUser.require()).thenReturn(admin);
        when(catalog.createHotel(eq(admin), any())).thenReturn(new HotelResponse(5, "IZM", "Anadolu İzmir", "İzmir",
                "Kordon 1", "0232", "izmir@test.local", "Deniz", true, "00000000000007D2"));
        mvc.perform(post("/api/v1/admin/hotels").header("Authorization", bearer(admin))
                        .contentType(MediaType.APPLICATION_JSON).content(HOTEL))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.id").value(5));

        String[] bad = {
                HOTEL.replace("\"IZM\"", "\"izm\""),
                "{\"hotelId\":1,\"code\":\"PENTHOUSE\",\"name\":\"x\",\"capacity\":2,\"description\":\"d\",\"basePrice\":100,\"isActive\":true}",
                "{\"hotelId\":1,\"code\":\"SUITE\",\"name\":\"x\",\"capacity\":2,\"description\":\"d\",\"basePrice\":-1,\"isActive\":true}"
        };
        String[] paths = {"/api/v1/admin/hotels", "/api/v1/admin/room-types", "/api/v1/admin/room-types"};
        for (int i = 0; i < bad.length; i++) {
            mvc.perform(post(paths[i]).header("Authorization", bearer(admin))
                            .contentType(MediaType.APPLICATION_JSON).content(bad[i]))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
        }
    }

    @Test
    void versionConflictIs409() throws Exception {
        when(currentUser.require()).thenReturn(admin);
        when(catalog.updateRoomType(eq(admin), eq(2), any())).thenThrow(
                DomainException.conflict("VERSION_CONFLICT", "Oda tipi başka biri tarafından değiştirildi."));
        when(catalog.roomTypes(1)).thenReturn(List.<RoomTypeResponse>of());
        mvc.perform(put("/api/v1/admin/room-types/2").header("Authorization", bearer(admin))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"hotelId\":1,\"code\":\"SUITE\",\"name\":\"Süit\",\"capacity\":4,\"description\":\"d\","
                                + "\"basePrice\":\"9000.00\",\"isActive\":true,\"version\":\"00000000000007D0\"}"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
    }

    // 18. gün: DELETE uçları. Silindi -> 204; kayıt kullanılıyorsa servis IN_USE fırlatır -> 409;
    // version parametresi yoksa 400; resepsiyonist silemez -> 403.
    @Test
    void deleteReturns204AndInUseIs409() throws Exception {
        when(currentUser.require()).thenReturn(admin);
        mvc.perform(delete("/api/v1/admin/season-prices/8").param("version", "00000000000007D0")
                        .header("Authorization", bearer(admin)))
                .andExpect(status().isNoContent());
        verify(catalog).deleteSeasonPrice(admin, 8, "00000000000007D0");

        doThrow(DomainException.conflict("IN_USE", "Bu kayıt kullanıldığı için silinemez."))
                .when(catalog).deleteRoomType(admin, 2, "00000000000007D0");
        mvc.perform(delete("/api/v1/admin/room-types/2").param("version", "00000000000007D0")
                        .header("Authorization", bearer(admin)))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("IN_USE"));

        mvc.perform(delete("/api/v1/admin/rooms/3").header("Authorization", bearer(admin)))
                .andExpect(status().isBadRequest());
        mvc.perform(delete("/api/v1/admin/extra-services/4").param("version", "00")
                        .header("Authorization", bearer(staff)))
                .andExpect(status().isForbidden());
    }
}
