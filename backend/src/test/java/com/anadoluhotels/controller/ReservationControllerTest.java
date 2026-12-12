package com.anadoluhotels.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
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
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.anadoluhotels.dto.ReservationDtos.PaymentMethodResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationSummary;
import com.anadoluhotels.repository.ReservationQueryRepository.Scope;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;
import com.anadoluhotels.security.UserAccount;
import com.anadoluhotels.service.ReservationService;

/**
 * ReservationController web katmanı testi (gerçek JWT ve güvenlik filtreleri, veritabanı yok).
 *
 * NE TEST EDER:
 *   - Token'sız rezervasyon açılamaz (401 JSON).
 *   - Geçerli istek 201 Created; misafir yanıtında roomNumber ALANI HİÇ YOK (NON_NULL).
 *   - Eksik/yanlış alanlar (partySize=0, tarih yok) 400 VALIDATION_ERROR.
 *   - Başkasının rezervasyonu servis 404 verince 404 JSON.
 *   - /me/reservations: misafir 200 sayfalı yanıt; resepsiyon token'ı 403 (URL kuralı); scope=xyz 400.
 *   - /payment-methods giriş yapmış herkese açık.
 * BAĞLANTILAR: ReservationController, SecurityConfig, GlobalExceptionHandler, RestSecurityHandlers.
 */
@WebMvcTest(controllers = ReservationController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class ReservationControllerTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JwtTokenService tokens;

    @MockitoBean
    private ReservationService reservations;

    @MockitoBean
    private CurrentUserService currentUser;

    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");
    private final UserAccount reception = new UserAccount(7, "r@test.local", "h", Role.RECEPTION, true, null, 3, 1, "Resepsiyon");

    private final LocalDate in = LocalDate.of(2026, 12, 20);

    private String bearer(UserAccount u) {
        return "Bearer " + tokens.issue(u).value();
    }

    private ReservationResponse guestView() {
        return new ReservationResponse(100, "AH-TEST", 1, "Anadolu İstanbul", "Standart", in, in.plusDays(2), 2,
                ReservationStatus.PENDING, "2500.00", Instant.parse("2026-12-12T07:30:00Z"),
                Instant.parse("2026-12-12T07:00:00Z"), null, Instant.parse("2026-12-12T07:00:00Z"),
                List.of(new NightPrice(in, "1250.00"), new NightPrice(in.plusDays(1), "1250.00")),
                List.of(), "00000000000007D1", null);
    }

    private static final String BODY = "{\"roomTypeId\":1,\"checkInDate\":\"2026-12-20\",\"checkOutDate\":\"2026-12-22\",\"partySize\":2}";

    @Test
    void createNeedsLogin() throws Exception {
        mvc.perform(post("/api/v1/reservations").contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.code").value("UNAUTHENTICATED"));
    }

    @Test
    void createReturns201AndHidesRoomNumberFromGuest() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        when(reservations.create(eq(guest), any())).thenReturn(guestView());
        mvc.perform(post("/api/v1/reservations").header("Authorization", bearer(guest))
                        .contentType(MediaType.APPLICATION_JSON).content(BODY))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.reservationCode").value("AH-TEST"))
                .andExpect(jsonPath("$.status").value("PENDING"))
                .andExpect(jsonPath("$.roomAmount").value("2500.00"))
                .andExpect(jsonPath("$.nights.length()").value(2))
                .andExpect(jsonPath("$.roomNumber").doesNotExist())
                .andExpect(jsonPath("$.confirmedAt").doesNotExist());
    }

    @Test
    void invalidBodyIs400() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        mvc.perform(post("/api/v1/reservations").header("Authorization", bearer(guest))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"roomTypeId\":1,\"checkOutDate\":\"2026-12-22\",\"partySize\":0}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
    }

    @Test
    void foreignReservationIs404() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        when(reservations.get(guest, 200)).thenThrow(DomainException.notFound("Rezervasyon bulunamadı."));
        mvc.perform(get("/api/v1/reservations/200").header("Authorization", bearer(guest)))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.code").value("NOT_FOUND"));
    }

    @Test
    void myReservationsOnlyForGuests() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        when(reservations.mine(guest, Scope.ACTIVE, 0, 20)).thenReturn(new PageResponse<>(List.of(
                new ReservationSummary(100, "AH-TEST", 1, "Anadolu İstanbul", "Standart", in, in.plusDays(2), 2,
                        ReservationStatus.CONFIRMED, "2500.00")), 0, 20, 1));
        mvc.perform(get("/api/v1/me/reservations").param("scope", "ACTIVE").header("Authorization", bearer(guest)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.items[0].status").value("CONFIRMED"))
                .andExpect(jsonPath("$.totalElements").value(1));

        mvc.perform(get("/api/v1/me/reservations").header("Authorization", bearer(reception)))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("FORBIDDEN"));

        mvc.perform(get("/api/v1/me/reservations").param("scope", "xyz").header("Authorization", bearer(guest)))
                .andExpect(status().isBadRequest());
    }

    @Test
    void paymentMethodsForAnyLoggedInUser() throws Exception {
        when(reservations.paymentMethods()).thenReturn(List.of(new PaymentMethodResponse("CARD", "Kart")));
        mvc.perform(get("/api/v1/payment-methods").header("Authorization", bearer(reception)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].code").value("CARD"));
        mvc.perform(get("/api/v1/payment-methods"))
                .andExpect(status().isUnauthorized());
    }
}
