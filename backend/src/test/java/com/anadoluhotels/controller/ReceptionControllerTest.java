package com.anadoluhotels.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.dto.ReceptionDtos.BillResponse;
import com.anadoluhotels.dto.ReceptionDtos.CheckoutResult;
import com.anadoluhotels.dto.ReceptionDtos.EventResponse;
import com.anadoluhotels.dto.ReceptionDtos.RoomStatusResponse;
import com.anadoluhotels.dto.ReceptionDtos.StayResponse;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;
import com.anadoluhotels.security.UserAccount;
import com.anadoluhotels.service.ReceptionService;

/**
 * ReceptionController web katmanı testi (gerçek JWT, veritabanı yok).
 *
 * NE TEST EDER:
 *   - Misafir token'ı resepsiyon uçlarına 403 (URL kuralı), token'sız 401.
 *   - Gün planı ve oda panosu JSON biçimi (eventType, plannedAt "...Z", oda durumu).
 *   - Check-in 201; procedure "ödenmemiş" (51004 -> 400) hatası istemciye aynen iletilir.
 *   - Hizmet eklemede adet 0 ve 101 -> 400; no-show gerekçesiz -> 400.
 *   - Check-out: parts alanı eksikse 400; geçerliyse COMPLETED/CLEANING ve isDemo.
 * BAĞLANTILAR: ReceptionController, SecurityConfig, GlobalExceptionHandler.
 */
@WebMvcTest(controllers = ReceptionController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class ReceptionControllerTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JwtTokenService tokens;

    @MockitoBean
    private ReceptionService reception;

    @MockitoBean
    private CurrentUserService currentUser;

    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");
    private final UserAccount staff = new UserAccount(7, "r@test.local", "h", Role.RECEPTION, true, null, 3, 1, "Resepsiyon");

    private static final String KEY = "9760e103-52ae-4a28-9c60-313f64e0ceba";

    private String bearer(UserAccount u) {
        return "Bearer " + tokens.issue(u).value();
    }

    @Test
    void guestsAndAnonymousAreKeptOut() throws Exception {
        mvc.perform(get("/api/v1/reception/events").header("Authorization", bearer(guest)))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("FORBIDDEN"));
        mvc.perform(post("/api/v1/reception/reservations/1/check-in"))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void dayPlanAndRoomBoard() throws Exception {
        when(currentUser.require()).thenReturn(staff);
        when(reception.todayEvents(eq(staff), isNull())).thenReturn(List.of(new EventResponse(1, 100, "AH-1", "101",
                "Ayşe Yılmaz", "ARRIVAL", Instant.parse("2026-12-13T11:00:00Z"), ReservationStatus.CONFIRMED)));
        when(reception.rooms(staff, 1)).thenReturn(List.of(new RoomStatusResponse(5, "101", 1, "Standart",
                RoomStatus.CLEANING, null, 33, "PENDING", null)));

        mvc.perform(get("/api/v1/reception/events").header("Authorization", bearer(staff)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].eventType").value("ARRIVAL"))
                .andExpect(jsonPath("$[0].plannedAt").value("2026-12-13T11:00:00Z"));
        mvc.perform(get("/api/v1/reception/rooms").param("hotelId", "1").header("Authorization", bearer(staff)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$[0].status").value("CLEANING"))
                .andExpect(jsonPath("$[0].openCleaningTaskId").value(33));
    }

    @Test
    void checkInCreatedAndUnpaidIs400() throws Exception {
        when(currentUser.require()).thenReturn(staff);
        when(reception.checkIn(staff, 100)).thenReturn(new StayResponse(51, 100, 1, "101",
                Instant.parse("2026-12-13T11:05:00Z"), null));
        mvc.perform(post("/api/v1/reception/reservations/100/check-in").header("Authorization", bearer(staff)))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.id").value(51))
                .andExpect(jsonPath("$.roomNumber").value("101"));

        when(reception.checkIn(staff, 101)).thenThrow(new DomainException(HttpStatus.BAD_REQUEST,
                "PAYMENT_AMOUNT_MISMATCH", "Oda bedeli tamamen ödenmeden check-in yapılamaz."));
        mvc.perform(post("/api/v1/reception/reservations/101/check-in").header("Authorization", bearer(staff)))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("PAYMENT_AMOUNT_MISMATCH"));
    }

    // 14. gün: rezervasyondan konaklama numarasını bulma; check-in yoksa 404.
    @Test
    void stayOfReservation() throws Exception {
        when(currentUser.require()).thenReturn(staff);
        when(reception.stayForReservation(staff, 100)).thenReturn(new StayResponse(51, 100, 1, "101",
                Instant.parse("2026-12-13T11:05:00Z"), null));
        mvc.perform(get("/api/v1/reception/reservations/100/stay").header("Authorization", bearer(staff)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(51))
                .andExpect(jsonPath("$.actualCheckOutAt").doesNotExist());

        when(reception.stayForReservation(staff, 102)).thenThrow(DomainException.notFound("Bu rezervasyon için check-in yapılmamış."));
        mvc.perform(get("/api/v1/reception/reservations/102/stay").header("Authorization", bearer(staff)))
                .andExpect(status().isNotFound());
        mvc.perform(get("/api/v1/reception/reservations/100/stay").header("Authorization", bearer(guest)))
                .andExpect(status().isForbidden());
    }

    @Test
    void bodyValidation() throws Exception {
        when(currentUser.require()).thenReturn(staff);
        for (String q : new String[] {"0", "101"}) {
            mvc.perform(post("/api/v1/reception/stays/51/services").header("Authorization", bearer(staff))
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"extraServiceId\":3,\"quantity\":" + q + "}"))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
        }
        mvc.perform(post("/api/v1/reception/reservations/100/no-show").header("Authorization", bearer(staff))
                        .contentType(MediaType.APPLICATION_JSON).content("{\"reason\":\"\"}"))
                .andExpect(status().isBadRequest());
        mvc.perform(post("/api/v1/reception/stays/51/check-out").header("Authorization", bearer(staff))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"lateCheckout\":false,\"idempotencyKey\":\"" + KEY + "\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void checkOutResultShape() throws Exception {
        when(currentUser.require()).thenReturn(staff);
        when(reception.checkOut(eq(staff), eq(51), any())).thenReturn(new CheckoutResult(51, 100,
                ReservationStatus.COMPLETED, RoomStatus.CLEANING, Instant.parse("2026-12-13T08:30:00Z"),
                new BillResponse(51, 100, "5000.00", "600.00", "0.00", "5600.00", "5600.00", "0.00", "5600.00",
                        "0.00", List.of(), List.of(), List.of(), List.of()), true));
        mvc.perform(post("/api/v1/reception/stays/51/check-out").header("Authorization", bearer(staff))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"lateCheckout\":false,\"idempotencyKey\":\"" + KEY + "\",\"parts\":"
                                + "[{\"methodCode\":\"CARD\",\"amount\":\"600.00\"}]}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.reservationStatus").value("COMPLETED"))
                .andExpect(jsonPath("$.roomStatus").value("CLEANING"))
                .andExpect(jsonPath("$.bill.balanceAmount").value("0.00"))
                .andExpect(jsonPath("$.isDemo").value(true));
    }
}
