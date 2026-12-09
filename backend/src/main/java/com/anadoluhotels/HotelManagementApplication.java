package com.anadoluhotels;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.scheduling.annotation.EnableScheduling;

/**
 * Backend uygulamasının giriş noktası (main metodu buradadır).
 *
 * NE YAPAR: Spring Boot'u başlatır; gömülü Tomcat 8080 portunda açılır,
 * com.anadoluhotels paketi ve alt paketlerindeki tüm @Configuration,
 * @RestController, @Service, @Repository sınıfları otomatik taranıp bean olarak kurulur.
 *
 * NEDEN BU PAKETTE: @SpringBootApplication yalnızca kendi paketini ve altını tarar.
 * Bu yüzden sınıf en üst pakette (com.anadoluhotels) durur; config/, common/,
 * controller/ altındaki her şey otomatik bulunur.
 *
 * BAĞLANTILAR:
 *  - Ayarlar src/main/resources/application.yml dosyasından okunur (DB adresi, CORS, mail).
 *  - Veritabanı şeması Spring tarafından DEĞİL, scripts/migrate.py ile kurulur
 *    (application.yml'de ddl-auto: validate; Hibernate tablo yaratmaz, sadece kontrol eder).
 *  - CI'da .github/workflows/ci.yml içindeki "backend" işi ./mvnw verify ile bu uygulamayı derler ve test eder.
 */
@SpringBootApplication
// @EnableScheduling: @Scheduled metotlarını çalıştırır. İleriki günlerde
// (a) süresi dolan PENDING rezervasyonları EXPIRED yapan iş ve
// (b) email_outbox tablosundaki bekleyen e-postaları gönderen iş bu sayede zamanlanacak.
@EnableScheduling
public class HotelManagementApplication {

    // JVM'in çağırdığı standart main metodu; SpringApplication.run uygulama bağlamını
    // (ApplicationContext) kurar ve web sunucusunu ayağa kaldırır.
    public static void main(String[] args) {
        SpringApplication.run(HotelManagementApplication.class, args);
    }
}
