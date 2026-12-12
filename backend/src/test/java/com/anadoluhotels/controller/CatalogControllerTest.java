package com.anadoluhotels.controller;

import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.when;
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
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.dto.CatalogDtos.AvailabilityOption;
import com.anadoluhotels.dto.CatalogDtos.AvailabilityResponse;
import com.anadoluhotels.dto.CatalogDtos.HotelSummary;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;
import com.anadoluhotels.service.CatalogService;

/**
 * CatalogController web katmanı testi (güvenlik filtreleri dahil, veritabanı yok).
 *
 * NE TEST EDER:
 *   - Katalog ve müsaitlik token'SIZ erişilebilir (SecurityConfig permitAll).
 *   - Para alanı JSON'da metin ("2500.00"), tarih "YYYY-MM-DD" biçiminde.
 *   - partySize=0, eksik checkInDate ve yanlış tarih biçimi 400 VALIDATION_ERROR (500 değil).
 *   - Aynı yolun POST'u (yazma) public değildir: token'sız 401.
 * BAĞLANTILAR: CatalogController, SecurityConfig, GlobalExceptionHandler.
 */
@WebMvcTest(controllers = CatalogController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class CatalogControllerTest {

    @Autowired
    private MockMvc mvc;

    @MockitoBean
    private CatalogService catalog;

    @Test
    void hotelsArePublic() throws Exception {
        when(catalog.hotels()).thenReturn(List.of(new HotelSummary(1, "IST", "Anadolu İstanbul", "İstanbul", null, null, 0)));
        mvc.perform(get("/api/v1/hotels"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].code").value("IST"));
    }

    @Test
    void availabilityIsPublicAndMoneyIsString() throws Exception {
        LocalDate in = LocalDate.of(2026, 12, 20);
        when(catalog.availability(eq(1), isNull(), eq(in), eq(in.plusDays(2)), eq(2))).thenReturn(
                new AvailabilityResponse(1, in, in.plusDays(2), 2, Instant.parse("2026-12-12T07:00:00Z"),
                        List.of(new AvailabilityOption(1, "Standart", 2, 3, "2500.00",
                                List.of(new NightPrice(in, "1250.00"), new NightPrice(in.plusDays(1), "1250.00"))))));
        mvc.perform(get("/api/v1/availability").param("hotelId", "1").param("checkInDate", "2026-12-20")
                        .param("checkOutDate", "2026-12-22").param("partySize", "2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.options[0].roomAmount").value("2500.00"))
                .andExpect(jsonPath("$.options[0].nights[0].nightDate").value("2026-12-20"))
                .andExpect(jsonPath("$.checkInDate").value("2026-12-20"));
    }

    @Test
    void invalidQueryParamsAre400() throws Exception {
        mvc.perform(get("/api/v1/availability").param("hotelId", "1").param("checkInDate", "2026-12-20")
                        .param("checkOutDate", "2026-12-22").param("partySize", "0"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
        mvc.perform(get("/api/v1/availability").param("hotelId", "1").param("checkOutDate", "2026-12-22")
                        .param("partySize", "2"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.fieldErrors[0].field").value("checkInDate"));
        mvc.perform(get("/api/v1/availability").param("hotelId", "1").param("checkInDate", "20-12-2026")
                        .param("checkOutDate", "2026-12-22").param("partySize", "2"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void writingToCatalogPathNeedsLogin() throws Exception {
        mvc.perform(post("/api/v1/hotels"))
                .andExpect(status().isUnauthorized());
    }
}
