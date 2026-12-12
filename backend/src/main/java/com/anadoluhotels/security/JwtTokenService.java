package com.anadoluhotels.security;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.stereotype.Service;

/**
 * Giriş başarılı olunca erişim token'ı (JWT) üretir.
 *
 * TOKEN İÇERİĞİ (claim'ler):
 *   sub  : kullanıcı id'si (users.id). Her istekte CurrentUserService bu id ile kullanıcıyı
 *          veritabanından tekrar okur: hesap sonradan pasifleştirilirse token süresi dolmasa da
 *          istek reddedilir.
 *   role : GUEST / RECEPTION / ADMIN. SecurityConfig bunu "ROLE_ADMIN" gibi yetkiye çevirir.
 *   iss  : "anadolu-hotels"; JwtConfig'teki decoder başka yayıncının token'ını kabul etmez.
 *   iat / exp : üretim ve bitiş zamanı (60 dakika). Süresi dolan token 401 alır.
 * NEDEN BU KADAR AZ? JWT şifreli değildir (Base64); içine yalnızca gizli olmayan bilgiler konur.
 * Otel id'si gibi yetki kapsamı token'a değil veritabanına bakılarak belirlenir (güncel kalsın).
 *
 * NEDEN Clock? Testte saat sabitlenip "exp tam 60 dakika sonra mı?" doğrulanabilsin (ClockConfig).
 * BAĞLANTILAR: JwtConfig (encoder), AuthService (çağırır), SecurityConfig (rol claim'i).
 */
@Service
public class JwtTokenService {

    /** SecurityConfig'teki yetki dönüştürücüsünün okuduğu claim adı. */
    public static final String ROLE_CLAIM = "role";

    private final JwtEncoder encoder;
    private final Clock clock;
    private final Duration ttl;
    private final String issuer;

    public JwtTokenService(JwtEncoder encoder, Clock clock,
                           @Value("${app.jwt.ttl-minutes:60}") long ttlMinutes,
                           @Value("${app.jwt.issuer:anadolu-hotels}") String issuer) {
        this.encoder = encoder;
        this.clock = clock;
        this.ttl = Duration.ofMinutes(ttlMinutes);
        this.issuer = issuer;
    }

    /** Üretilen token ve saniye cinsinden ömrü (AuthResponse.expiresIn = 3600). */
    public record IssuedToken(String value, long expiresInSeconds) {
    }

    public IssuedToken issue(UserAccount user) {
        Instant now = Instant.now(clock);
        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer(issuer)
                .subject(String.valueOf(user.id()))
                .issuedAt(now)
                .expiresAt(now.plus(ttl))
                .claim(ROLE_CLAIM, user.role().name())
                .build();
        // Başlıkta algoritmayı açıkça HS256 yazıyoruz; decoder da yalnızca HS256 kabul eder.
        JwsHeader header = JwsHeader.with(MacAlgorithm.HS256).build();
        String token = encoder.encode(JwtEncoderParameters.from(header, claims)).getTokenValue();
        return new IssuedToken(token, ttl.toSeconds());
    }
}
