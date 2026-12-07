package com.anadoluhotels.config;

import java.time.Clock;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Uygulamanın tek saat kaynağı. Olay zamanları UTC'dir; testlerde sabit saat inject edilebilir.
 */
@Configuration
public class ClockConfig {

    @Bean
    public Clock clock() {
        return Clock.systemUTC();
    }
}
