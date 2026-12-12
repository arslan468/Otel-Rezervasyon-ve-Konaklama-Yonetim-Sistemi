package com.anadoluhotels.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;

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
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.config.ClockConfig;
import com.anadoluhotels.config.SecurityConfig;
import com.anadoluhotels.dto.PaymentDtos.CancellationResult;
import com.anadoluhotels.dto.PaymentDtos.PaymentResult;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.security.JwtConfig;
import com.anadoluhotels.security.JwtTokenService;
import com.anadoluhotels.security.RestSecurityHandlers;
import com.anadoluhotels.security.UserAccount;
import com.anadoluhotels.service.PaymentService;

/**
 * PaymentController web katmanı testi (gerçek JWT, veritabanı yok).
 *
 * NE TEST EDER:
 *   - Token'sız ödeme 401.
 *   - Başarılı ödeme 200; JSON'da alan adı tam "isDemo" (Jackson'ın "demo"ya çevirmesine izin yok),
 *     tutarlar metin.
 *   - Gövde doğrulaması: idempotencyKey yok, parça listesi boş, tutar negatif veya 3 ondalıklı
 *     -> 400 VALIDATION_ERROR.
 *   - Süresi dolmuş blokaj (procedure 51002 -> servis 410 HOLD_EXPIRED) aynen istemciye iletilir.
 *   - İptal: gerekçe boşsa 400; geçerliyse iade tutarıyla 200.
 * BAĞLANTILAR: PaymentController, SecurityConfig, GlobalExceptionHandler, SqlErrorTranslator (410 kodu).
 */
@WebMvcTest(controllers = PaymentController.class)
@Import({SecurityConfig.class, JwtConfig.class, JwtTokenService.class, RestSecurityHandlers.class, ClockConfig.class})
class PaymentControllerTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private JwtTokenService tokens;

    @MockitoBean
    private PaymentService payments;

    @MockitoBean
    private CurrentUserService currentUser;

    private final UserAccount guest = new UserAccount(5, "ayse@test.local", "h", Role.GUEST, true, 11, null, null, "Ayşe");

    private static final String KEY = "35fbfe91-1486-4f79-8dbf-6565879a9f60";
    private static final String PAY = "{\"idempotencyKey\":\"" + KEY + "\",\"parts\":["
            + "{\"methodCode\":\"CARD\",\"amount\":\"4000.00\"},{\"methodCode\":\"CASH\",\"amount\":\"1000.00\"}]}";

    private String bearer() {
        return "Bearer " + tokens.issue(guest).value();
    }

    @Test
    void paymentNeedsLogin() throws Exception {
        mvc.perform(post("/api/v1/reservations/100/demo-payment").contentType(MediaType.APPLICATION_JSON).content(PAY))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void successfulPaymentShape() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        when(payments.pay(eq(guest), eq(100), any())).thenReturn(new PaymentResult(100, ReservationStatus.CONFIRMED, 31,
                "5000.00", "5000.00", Instant.parse("2026-12-12T07:10:00Z"), true));
        mvc.perform(post("/api/v1/reservations/100/demo-payment").header("Authorization", bearer())
                        .contentType(MediaType.APPLICATION_JSON).content(PAY))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("CONFIRMED"))
                .andExpect(jsonPath("$.operationId").value(31))
                .andExpect(jsonPath("$.paidAmount").value("5000.00"))
                .andExpect(jsonPath("$.isDemo").value(true))
                .andExpect(jsonPath("$.demo").doesNotExist());
    }

    @Test
    void invalidPaymentBodiesAre400() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        String[] bodies = {
                "{\"parts\":[{\"methodCode\":\"CARD\",\"amount\":\"10.00\"}]}",                              // anahtar yok
                "{\"idempotencyKey\":\"" + KEY + "\",\"parts\":[]}",                                          // parça yok
                "{\"idempotencyKey\":\"" + KEY + "\",\"parts\":[{\"methodCode\":\"CARD\",\"amount\":\"-5\"}]}",   // negatif
                "{\"idempotencyKey\":\"" + KEY + "\",\"parts\":[{\"methodCode\":\"CARD\",\"amount\":\"1.005\"}]}", // 3 ondalık
                "{\"idempotencyKey\":\"" + KEY + "\",\"parts\":[{\"methodCode\":\"card'--\",\"amount\":\"10\"}]}"  // biçimsiz kod
        };
        for (String body : bodies) {
            mvc.perform(post("/api/v1/reservations/100/demo-payment").header("Authorization", bearer())
                            .contentType(MediaType.APPLICATION_JSON).content(body))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("VALIDATION_ERROR"));
        }
    }

    @Test
    void expiredHoldIs410() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        when(payments.pay(eq(guest), eq(100), any())).thenThrow(
                new DomainException(HttpStatus.GONE, "HOLD_EXPIRED", "Ödeme süresi doldu; lütfen yeniden arama yapın."));
        mvc.perform(post("/api/v1/reservations/100/demo-payment").header("Authorization", bearer())
                        .contentType(MediaType.APPLICATION_JSON).content(PAY))
                .andExpect(status().isGone())
                .andExpect(jsonPath("$.code").value("HOLD_EXPIRED"));
    }

    @Test
    void cancelValidatesReasonAndReturnsRefund() throws Exception {
        when(currentUser.require()).thenReturn(guest);
        mvc.perform(post("/api/v1/reservations/100/cancel").header("Authorization", bearer())
                        .contentType(MediaType.APPLICATION_JSON).content("{\"reason\":\"  \",\"idempotencyKey\":\"" + KEY + "\"}"))
                .andExpect(status().isBadRequest());

        when(payments.cancel(eq(guest), eq(100), any())).thenReturn(
                new CancellationResult(100, ReservationStatus.CANCELLED, "2500.00", "2500.00", true));
        mvc.perform(post("/api/v1/reservations/100/cancel").header("Authorization", bearer())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"reason\":\"Plan değişti\",\"idempotencyKey\":\"" + KEY + "\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("CANCELLED"))
                .andExpect(jsonPath("$.refundAmount").value("2500.00"))
                .andExpect(jsonPath("$.isDemo").value(true));
    }
}
