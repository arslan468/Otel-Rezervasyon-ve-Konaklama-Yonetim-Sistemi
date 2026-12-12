package com.anadoluhotels.config;

import java.time.Clock;
import java.time.LocalDate;
import java.util.Locale;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.context.annotation.Profile;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.repository.UserAccountRepository;

/**
 * Sunum (demo) giriş hesaplarını oluşturur — YALNIZCA "demo" profilinde.
 *
 * NE YAPAR (uygulama açılırken bir kez, ApplicationRunner):
 *   - yonetici@anadoluhotels.local           : ADMIN, hesabı olmayan genel müdür personeline bağlı
 *   - resepsiyon.<otel>@anadoluhotels.local  : RECEPTION, her otelin (IST, ANK, SIV, CNK) ilk resepsiyonisti
 *   - misafir@anadoluhotels.local            : GUEST, demo verisindeki "misafirist1@ornek.local" misafiri
 *   Hepsinin parolası DEMO_PASSWORD ortam değişkeninden gelir ve BCrypt hash'i yazılır.
 *
 * NEDEN SQL seed'i değil Java? Parola hash'ini BCrypt ile üretmek gerekiyor; sabit bir hash'i
 * herkese açık repoya koymak, parolayı da repoya koymak demek olurdu. Böylece parola yalnızca
 * Mac'teki .env'de durur, log'a da yazılmaz.
 * İDEMPOTENT: Aynı e-posta varsa o hesap atlanır; uygulama her açıldığında tekrar çalışsa da
 * ikinci kopya oluşmaz (UQ_users_email zaten engellerdi). Parola boş/kısaysa hiçbir şey yapmaz.
 * NEDEN @Profile("demo")? Testlerde ve demo dışı ortamlarda istemeden hesap açılmasın.
 *
 * BAĞLANTILAR: docker-compose.yml (SPRING_PROFILES_ACTIVE=demo, DEMO_PASSWORD), seed/001 personel,
 * seed/002 demo misafirleri, UserAccountRepository, DemoAccountInitializerTest.
 */
@Component
@Profile("demo")
public class DemoAccountInitializer implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(DemoAccountInitializer.class);

    static final String ADMIN_EMAIL = "yonetici@anadoluhotels.local";
    static final String GUEST_EMAIL = "misafir@anadoluhotels.local";
    static final String DEMO_GUEST_SOURCE_EMAIL = "misafirist1@ornek.local";
    static final int MIN_PASSWORD_LENGTH = 10;

    private final UserAccountRepository users;
    private final PasswordEncoder passwordEncoder;
    private final Clock clock;
    private final String demoPassword;

    public DemoAccountInitializer(UserAccountRepository users, PasswordEncoder passwordEncoder, Clock clock,
                                  @Value("${app.demo-password:}") String demoPassword) {
        this.users = users;
        this.passwordEncoder = passwordEncoder;
        this.clock = clock;
        this.demoPassword = demoPassword;
    }

    @Override
    @Transactional   // hesapların hepsi ya birlikte açılır ya hiçbiri (yarım demo kurulumu olmasın)
    public void run(ApplicationArguments args) {
        if (demoPassword == null || demoPassword.length() < MIN_PASSWORD_LENGTH) {
            log.warn("DEMO_PASSWORD boş veya {} karakterden kısa; demo hesapları oluşturulmadı.", MIN_PASSWORD_LENGTH);
            return;
        }
        // Aynı parola için tek hash yeterli (her BCrypt hash'i kendi tuzunu içerir; tek hash'i
        // birden çok satıra yazmak güvenliği değiştirmez, açılışı hızlandırır).
        String hash = passwordEncoder.encode(demoPassword);
        int created = 0;

        if (!users.emailExists(ADMIN_EMAIL)) {
            int managerStaff = users.freeOrNewManagerStaff(LocalDate.now(clock));
            users.insertUser(ADMIN_EMAIL, hash, Role.ADMIN, null, managerStaff);
            created++;
        }
        for (UserAccountRepository.HotelStaff hs : users.firstFreeReceptionPerHotel()) {
            String email = "resepsiyon." + hs.hotelCode().toLowerCase(Locale.ROOT) + "@anadoluhotels.local";
            if (!users.emailExists(email)) {
                users.insertUser(email, hash, Role.RECEPTION, null, hs.staffId());
                created++;
            }
        }
        if (!users.emailExists(GUEST_EMAIL)) {
            var guestId = users.guestWithoutUserByEmail(DEMO_GUEST_SOURCE_EMAIL);
            if (guestId.isPresent()) {
                users.insertUser(GUEST_EMAIL, hash, Role.GUEST, guestId.get(), null);
                created++;
            } else {
                log.warn("Demo misafir hesabı için {} misafiri bulunamadı (seed/002 çalıştı mı?).", DEMO_GUEST_SOURCE_EMAIL);
            }
        }
        // Parola ASLA log'a yazılmaz; yalnızca kaç hesap açıldığı.
        log.info("Demo hesapları hazır: {} yeni hesap oluşturuldu.", created);
    }
}
