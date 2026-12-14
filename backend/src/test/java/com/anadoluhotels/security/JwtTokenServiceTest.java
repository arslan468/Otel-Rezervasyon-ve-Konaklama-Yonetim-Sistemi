package com.anadoluhotels.security;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Clock;
import java.time.Duration;
import java.util.Base64;

import javax.crypto.SecretKey;

import org.junit.jupiter.api.Test;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;

import com.anadoluhotels.common.DomainEnums.Role;

/**
 * JWT üretim/doğrulama birim testi (Spring bağlamı ve veritabanı YOK).
 *
 * NE TEST EDER:
 *   1) Üretilen token, aynı anahtarla kurulan decoder'dan geçer; sub = kullanıcı id, role = rol,
 *      iss = anadolu-hotels ve ömür tam 60 dakika.
 *   2) Token'ın bir karakteri bile değiştirilirse imza tutmaz (JwtException) -> SecurityConfig 401 verir.
 *   3) Başka anahtarla imzalanmış token kabul edilmez.
 *   4) 32 bayttan kısa anahtar uygulamanın açılmasını engeller (güvensiz yapılandırma erken yakalanır).
 * BAĞLANTILAR: JwtConfig, JwtTokenService.
 */
class JwtTokenServiceTest {

    private final JwtConfig config = new JwtConfig();
    private final SecretKey key = config.jwtSecretKey(Base64.getEncoder().encodeToString(new byte[32]));
    private final JwtTokenService service = new JwtTokenService(config.jwtEncoder(key), Clock.systemUTC(), 60, "anadolu-hotels");
    private final JwtDecoder decoder = config.jwtDecoder(key, "anadolu-hotels");

    private final UserAccount admin = new UserAccount(7, "yonetici@test.local", "hash", Role.ADMIN, true, null, 3, null, "Yönetici");

    @Test
    void issuedTokenRoundTrips() {
        JwtTokenService.IssuedToken token = service.issue(admin);
        Jwt jwt = decoder.decode(token.value());

        assertThat(jwt.getSubject()).isEqualTo("7");                                   // users.id
        assertThat(jwt.getClaimAsString(JwtTokenService.ROLE_CLAIM)).isEqualTo("ADMIN");
        assertThat(jwt.getClaimAsString("iss")).isEqualTo("anadolu-hotels");
        assertThat(Duration.between(jwt.getIssuedAt(), jwt.getExpiresAt())).isEqualTo(Duration.ofMinutes(60));
        assertThat(token.expiresInSeconds()).isEqualTo(3600);
        // Gizli bilgi token'a girmemeli (JWT şifreli değildir).
        assertThat(jwt.getClaims()).doesNotContainKeys("password", "passwordHash", "email");
    }

    @Test
    void tamperedTokenIsRejected() {
        String token = service.issue(admin).value();
        // İmzanın İLK karakterini değiştir: imza artık içerikle uyuşmaz.
        // NEDEN son karakter değil? HS256 imzası 32 bayt = 43 base64url karakter; son karakterin
        // yalnız 4 biti veriye karşılık gelir, 2 biti dolgudur. 'A' (000000) ile 'B' (000001)
        // sadece dolgu bitinde farklı olduğundan son karakteri A<->B yapmak aynı baytlara çözülür
        // ve token GEÇERLİ kalır; test imzaya göre arada bir düşüyordu (14 Aralık CI).
        // İlk karakterin 6 bitinin hepsi veridir; değişiklik imza baytını kesin bozar.
        int sigStart = token.lastIndexOf('.') + 1;
        char first = token.charAt(sigStart);
        String tampered = token.substring(0, sigStart) + (first == 'A' ? 'B' : 'A') + token.substring(sigStart + 1);
        assertThatThrownBy(() -> decoder.decode(tampered)).isInstanceOf(JwtException.class);
    }

    @Test
    void tokenFromAnotherKeyIsRejected() {
        byte[] other = new byte[32];
        other[0] = 1;
        SecretKey otherKey = config.jwtSecretKey(Base64.getEncoder().encodeToString(other));
        String foreign = new JwtTokenService(config.jwtEncoder(otherKey), Clock.systemUTC(), 60, "anadolu-hotels")
                .issue(admin).value();
        assertThatThrownBy(() -> decoder.decode(foreign)).isInstanceOf(JwtException.class);
    }

    @Test
    void shortSecretFailsFast() {
        String shortKey = Base64.getEncoder().encodeToString(new byte[16]);
        assertThatThrownBy(() -> config.jwtSecretKey(shortKey)).isInstanceOf(IllegalStateException.class);
    }
}
