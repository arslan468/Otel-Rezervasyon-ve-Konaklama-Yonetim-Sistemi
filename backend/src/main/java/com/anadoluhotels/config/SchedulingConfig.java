package com.anadoluhotels.config;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableScheduling;

/**
 * @Scheduled işlerini açar (şimdilik tek iş: ReservationExpiryJob).
 *
 * NEDEN ayrı ve koşullu? @EnableScheduling ana sınıfa yazılsaydı her test bağlamında da zamanlayıcı
 * kurulurdu. app.jobs.enabled=false iken (testler, ikinci backend kopyası) hiç açılmaz.
 * BAĞLANTILAR: ReservationExpiryJob, application.yml (app.jobs.enabled).
 */
@Configuration
@EnableScheduling
@ConditionalOnProperty(name = "app.jobs.enabled", havingValue = "true", matchIfMissing = true)
public class SchedulingConfig {
}
