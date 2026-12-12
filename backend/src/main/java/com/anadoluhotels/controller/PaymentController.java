package com.anadoluhotels.controller;

import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.dto.PaymentDtos.CancelRequest;
import com.anadoluhotels.dto.PaymentDtos.CancellationResult;
import com.anadoluhotels.dto.PaymentDtos.PaymentRequest;
import com.anadoluhotels.dto.PaymentDtos.PaymentResult;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.PaymentService;

import jakarta.validation.Valid;

/**
 * Rezervasyonun demo ödemesi ve iptali (giriş zorunlu; sahibi veya yetkili personel).
 *
 *   POST /api/v1/reservations/{id}/demo-payment : PENDING -> CONFIRMED (PaymentRequest -> PaymentResult)
 *   POST /api/v1/reservations/{id}/cancel       : PENDING/CONFIRMED -> CANCELLED (CancelRequest -> CancellationResult)
 *
 * NEDEN 200 ve 201 değil? Yeni bir "kaynak adresi" oluşmuyor; var olan rezervasyonun durumu
 * değişiyor. Tekrarlanan istek de aynı sonucu 200 ile döner (idempotent).
 *
 * HATA YANITLARI (frontend'in göstereceği ekranlar, sözleşme 9.3 sonu):
 *   410 HOLD_EXPIRED -> "süre doldu, yeniden ara"; 409 INVALID_STATUS -> durum uygun değil;
 *   400 PAYMENT_AMOUNT_MISMATCH -> tutar oda bedeline eşit değil; 404 -> rezervasyon yok/senin değil.
 * BAĞLANTILAR: PaymentService, ReservationController (aynı /reservations altında), PaymentControllerTest.
 */
@RestController
@RequestMapping("/api/v1/reservations/{id}")
public class PaymentController {

    private final PaymentService payments;
    private final CurrentUserService currentUser;

    public PaymentController(PaymentService payments, CurrentUserService currentUser) {
        this.payments = payments;
        this.currentUser = currentUser;
    }

    @PostMapping("/demo-payment")
    public PaymentResult pay(@PathVariable int id, @Valid @RequestBody PaymentRequest request) {
        return payments.pay(currentUser.require(), id, request);
    }

    @PostMapping("/cancel")
    public CancellationResult cancel(@PathVariable int id, @Valid @RequestBody CancelRequest request) {
        return payments.cancel(currentUser.require(), id, request);
    }
}
