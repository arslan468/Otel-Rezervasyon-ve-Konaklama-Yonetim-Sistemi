package com.anadoluhotels.security;

import java.security.SecureRandom;
import java.util.Base64;

import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.jwt.NimbusJwtEncoder;

import com.nimbusds.jose.jwk.source.ImmutableSecret;

/**
 * JWT imzalama/doğrulama ve parola hash'leme bean'leri.
 *
 * NE YAPAR:
 *   - jwtSecretKey : application.yml app.jwt.secret-base64 (ortam değişkeni JWT_SECRET_BASE64) değerinden
 *                    HS256 için gizli anahtar üretir.
 *   - jwtEncoder   : giriş başarılı olunca JwtTokenService token'ı bununla İMZALAR.
 *   - jwtDecoder   : her istekte Spring Security (oauth2ResourceServer) gelen token'ın imzasını,
 *                    süresini ("exp") ve yayıncısını ("iss") bununla DOĞRULAR.
 *   - passwordEncoder: BCrypt. users.password_hash sütununa düz parola değil BCrypt hash'i yazılır.
 *
 * NEDEN HS256 (simetrik)? Token'ı imzalayan ve doğrulayan aynı uygulama; tek bir gizli anahtar
 * yeterli. Birden çok servis olsaydı RS256 (özel/açık anahtar) tercih edilirdi.
 * NEDEN JJWT gibi ek kütüphane yok? Spring Security'nin kendi Nimbus tabanlı sınıfları yeterli
 * (docs/project-contract.md: "ayrıca JJWT bağımlılığı yok").
 * NEDEN BCrypt? Yavaş ve tuzlu (salt) bir hash: aynı parola iki kullanıcıda farklı hash üretir,
 * veritabanı sızsa bile parolayı kaba kuvvetle bulmak çok pahalıdır. BCrypt girdinin yalnızca
 * ilk 72 baytını kullandığı için kayıt formu parolayı 10..72 ASCII karakterle sınırlar.
 *
 * JWT ŞİFRELİ DEĞİLDİR (hoca sorusu): Token Base64 ile kodlanmıştır, içeriği herkes okuyabilir;
 * imza yalnızca DEĞİŞTİRİLEMEDİĞİNİ garanti eder. Bu yüzden token'a parola, kimlik no gibi gizli
 * bilgi konmaz; yalnızca kullanıcı id'si ve rol.
 *
 * BAĞLANTILAR: SecurityConfig (decoder ile doğrulama), JwtTokenService (encoder ile üretim),
 * AuthService ve DemoAccountInitializer (passwordEncoder).
 */
@Configuration
public class JwtConfig {

    private static final Logger log = LoggerFactory.getLogger(JwtConfig.class);

    /** HS256 en az 256 bit (32 bayt) anahtar ister; daha kısası güvensizdir ve reddedilir. */
    static final int MIN_SECRET_BYTES = 32;

    @Bean
    public SecretKey jwtSecretKey(@Value("${app.jwt.secret-base64:}") String secretBase64) {
        byte[] bytes;
        if (secretBase64 == null || secretBase64.isBlank()) {
            // Yerel geliştirme kolaylığı: anahtar verilmemişse rastgele üret. Canlıda docker-compose
            // JWT_SECRET_BASE64'ü zorunlu kılar, bu yol orada hiç çalışmaz.
            bytes = new byte[MIN_SECRET_BYTES];
            new SecureRandom().nextBytes(bytes);
            log.warn("JWT_SECRET_BASE64 tanımlı değil; geçici rastgele anahtar üretildi (yeniden başlatınca token'lar geçersiz olur).");
        } else {
            bytes = Base64.getDecoder().decode(secretBase64.trim());
            if (bytes.length < MIN_SECRET_BYTES) {
                throw new IllegalStateException("JWT_SECRET_BASE64 en az 32 bayt olmalı (openssl rand -base64 32).");
            }
        }
        return new SecretKeySpec(bytes, "HmacSHA256");
    }

    @Bean
    public JwtEncoder jwtEncoder(SecretKey jwtSecretKey) {
        // ImmutableSecret: Nimbus'a "imza için hep bu anahtarı kullan" demenin yolu.
        return new NimbusJwtEncoder(new ImmutableSecret<>(jwtSecretKey));
    }

    @Bean
    public JwtDecoder jwtDecoder(SecretKey jwtSecretKey, @Value("${app.jwt.issuer:anadolu-hotels}") String issuer) {
        NimbusJwtDecoder decoder = NimbusJwtDecoder.withSecretKey(jwtSecretKey)
                .macAlgorithm(MacAlgorithm.HS256)
                .build();
        // Varsayılan doğrulayıcılar (exp/nbf, 60 sn saat kayması toleransı) + "iss" bizim olmalı.
        decoder.setJwtValidator(JwtValidators.createDefaultWithIssuer(issuer));
        return decoder;
    }

    @Bean
    public PasswordEncoder passwordEncoder() {
        // Maliyet faktörü 10 (varsayılan): bir hash ~100 ms; giriş için kabul edilebilir, saldırı için pahalı.
        return new BCryptPasswordEncoder();
    }
}
