package com.anadoluhotels.controller;

import java.util.Map;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Basit canlılık kontrolü: GET /api/v1/health -> {"status":"UP"}.
 *
 * NE YAPAR: Uygulama ayaktaysa 200 ve UP döner.
 *
 * NEDEN: Docker healthcheck, Cloudflare Tunnel arkasındaki canlı sistemin izlenmesi ve
 * sunumda "backend çalışıyor mu?" sorusu için en basit uç. Sürüm, veritabanı adı veya
 * kimlik bilgisi döndürmez; böylece kimliksiz erişilse de bilgi sızdırmaz.
 *
 * BAĞLANTILAR: SecurityConfig bu yolu permitAll ile açar; HealthControllerTest doğrular.
 * /api/v1 öneki tüm API'nin sürüm önekidir; ileride v2 gerekirse eski istemciler bozulmaz.
 */
@RestController                 // Dönen nesne doğrudan JSON olarak yazılır (view/HTML yok).
@RequestMapping("/api/v1")      // Bu sınıftaki tüm yolların ortak öneki.
public class HealthController {

    @GetMapping("/health")
    public Map<String, String> health() {
        // Map.of değişmez bir map üretir; Jackson bunu {"status":"UP"} olarak serileştirir.
        return Map.of("status", "UP");
    }
}
