package com.anadoluhotels.controller;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.dto.ReservationDtos.CreateReservationRequest;
import com.anadoluhotels.dto.ReservationDtos.PaymentMethodResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationSummary;
import com.anadoluhotels.repository.ReservationQueryRepository.Scope;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.ReservationService;

import jakarta.validation.Valid;

/**
 * Rezervasyon uç noktaları (giriş zorunlu; SecurityConfig "/api/v1/**" authenticated).
 *
 *   POST /api/v1/reservations              : 30 dakikalık ödeme bekleyen (PENDING) rezervasyon açar, 201
 *   GET  /api/v1/reservations/{id}         : ayrıntı; sahibi veya yetkili personel görür, başkasına 404
 *   GET  /api/v1/me/reservations?scope=&page=&size= : misafirin listesi (yalnız GUEST rolü)
 *   GET  /api/v1/payment-methods           : ödeme ekranındaki yöntemler
 *
 * AKIŞ (frontend): müsaitlik araması (CatalogController) -> oda tipi seç -> POST /reservations ->
 * dönen holdExpiresAt/serverTime ile geri sayım -> POST /reservations/{id}/demo-payment
 * (PaymentController). Süre dolarsa ödeme 410 HOLD_EXPIRED döner.
 *
 * Controller ince tutulur: kullanıcıyı CurrentUserService'ten alır, işi ReservationService'e verir.
 * @Valid: CreateReservationRequest üzerindeki @NotNull/@Min/@Max kuralları; ihlal 400 VALIDATION_ERROR.
 * scope parametresi enum'a çevrilir; geçersiz değer (ör. scope=xyz) 400 (MethodArgumentTypeMismatch).
 * BAĞLANTILAR: ReservationService, CurrentUserService, SecurityConfig (/me/** GUEST),
 * GlobalExceptionHandler, ReservationControllerTest.
 */
@RestController
@RequestMapping("/api/v1")
public class ReservationController {

    private final ReservationService reservations;
    private final CurrentUserService currentUser;

    public ReservationController(ReservationService reservations, CurrentUserService currentUser) {
        this.reservations = reservations;
        this.currentUser = currentUser;
    }

    @PostMapping("/reservations")
    @ResponseStatus(HttpStatus.CREATED)   // yeni kaynak oluştu: 200 değil 201
    public ReservationResponse create(@Valid @RequestBody CreateReservationRequest request) {
        return reservations.create(currentUser.require(), request);
    }

    @GetMapping("/reservations/{id}")
    public ReservationResponse get(@PathVariable int id) {
        return reservations.get(currentUser.require(), id);
    }

    @GetMapping("/me/reservations")
    public PageResponse<ReservationSummary> mine(@RequestParam(defaultValue = "ALL") Scope scope,
                                                 @RequestParam(defaultValue = "0") int page,
                                                 @RequestParam(defaultValue = "20") int size) {
        return reservations.mine(currentUser.require(), scope, page, size);
    }

    @GetMapping("/payment-methods")
    public List<PaymentMethodResponse> paymentMethods() {
        return reservations.paymentMethods();
    }
}
