package com.anadoluhotels.controller;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.dto.AuthDtos.AuthResponse;
import com.anadoluhotels.dto.AuthDtos.LoginRequest;
import com.anadoluhotels.dto.AuthDtos.RegisterRequest;
import com.anadoluhotels.dto.AuthDtos.UserSummary;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.AuthService;

import jakarta.validation.Valid;

/**
 * Kimlik doğrulama uç noktaları (docs/project-contract.md bölüm 9.2).
 *
 *   POST /api/v1/auth/login    (herkese açık) : e-posta + parola -> AuthResponse (JWT)
 *   POST /api/v1/auth/register (herkese açık) : misafir kaydı -> AuthResponse, 201
 *   GET  /api/v1/auth/me       (giriş gerekli): token sahibinin özeti (UserSummary)
 *
 * KATMANLAR (hoca sorusu "bir istek nereden geçer?"):
 *   SecurityConfig filtreleri (token doğrulama) -> bu Controller (HTTP, @Valid doğrulama)
 *   -> AuthService (iş kuralı, transaction) -> UserAccountRepository (SQL) -> SQL Server.
 * Controller iş kuralı içermez; yalnızca isteği servise iletir ve HTTP durum kodunu belirler.
 *
 * BAĞLANTILAR: SecurityConfig (login/register permitAll, me authenticated), AuthService,
 * CurrentUserService, AuthControllerTest.
 */
@RestController
@RequestMapping("/api/v1/auth")
public class AuthController {

    private final AuthService authService;
    private final CurrentUserService currentUser;

    public AuthController(AuthService authService, CurrentUserService currentUser) {
        this.authService = authService;
        this.currentUser = currentUser;
    }

    @PostMapping("/login")
    public AuthResponse login(@Valid @RequestBody LoginRequest request) {
        return authService.login(request);
    }

    @PostMapping("/register")
    @ResponseStatus(HttpStatus.CREATED)   // yeni kaynak (hesap) oluştu -> 201
    public AuthResponse register(@Valid @RequestBody RegisterRequest request) {
        return authService.register(request);
    }

    @GetMapping("/me")
    public UserSummary me() {
        return UserSummary.from(currentUser.require());
    }
}
