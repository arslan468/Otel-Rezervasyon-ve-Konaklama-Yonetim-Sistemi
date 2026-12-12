package com.anadoluhotels.security;

import java.util.Optional;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.repository.UserAccountRepository;

/**
 * "Bu isteği kim yapıyor?" sorusunun tek cevabı.
 *
 * NE YAPAR: Spring Security'nin doğruladığı JWT'nin "sub" claim'inden (users.id) kullanıcıyı
 * veritabanından okur ve hâlâ aktif mi diye bakar.
 *   - current()  : giriş yoksa Optional.empty() (public endpoint'lerde isteğe bağlı kullanıcı).
 *   - require()  : giriş yoksa ya da hesap/personel pasifse 401 UNAUTHENTICATED.
 *
 * NEDEN her istekte veritabanı? JWT 60 dakika geçerli; yönetici bu sürede bir hesabı veya
 * personeli pasifleştirirse token'ın bitmesini beklemeden erişim kesilmeli (sözleşme bölüm 9.1).
 * Bu tek satırlık birincil anahtar sorgusu ucuzdur (PK_users).
 *
 * BAĞLANTILAR: AuthController (/auth/me). 10.–11. günde rezervasyon/resepsiyon servisleri,
 * ProcedureExecutor'a geçecekleri actor id'yi buradan alacak (SESSION_CONTEXT ve yetki kontrolü).
 */
@Service
public class CurrentUserService {

    private final UserAccountRepository users;

    public CurrentUserService(UserAccountRepository users) {
        this.users = users;
    }

    public Optional<UserAccount> current() {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (!(auth instanceof JwtAuthenticationToken jwtAuth)) {
            return Optional.empty();   // anonim istek (public endpoint)
        }
        int userId;
        try {
            userId = Integer.parseInt(jwtAuth.getToken().getSubject());
        } catch (NumberFormatException ex) {
            return Optional.empty();   // bizim üretmediğimiz biçimde "sub": tanınmayan kullanıcı
        }
        return users.findById(userId).filter(UserAccount::active);
    }

    public UserAccount require() {
        return current().orElseThrow(() -> new DomainException(HttpStatus.UNAUTHORIZED, "UNAUTHENTICATED",
                "Oturum geçersiz veya hesap pasif; lütfen tekrar giriş yapın."));
    }
}
