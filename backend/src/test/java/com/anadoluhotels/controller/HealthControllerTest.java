package com.anadoluhotels.controller;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/**
 * HealthController birim testi.
 *
 * NE TEST EDER: GET /api/v1/health çağrısının 200 OK ve {"status":"UP"} döndüğünü.
 *
 * NEDEN standaloneSetup: Tüm Spring bağlamını (veritabanı bağlantısı dahil) açmadan sadece bu
 * controller'ı sahte bir MVC ortamında çalıştırır. Böylece CI'daki "backend" işi SQL Server'a
 * ihtiyaç duymadan saniyeler içinde biter. (Veritabanı testleri ayrı "database" işinde koşar.)
 *
 * BAĞLANTILAR: .github/workflows/ci.yml -> ./mvnw -B verify bu testi çalıştırır.
 */
class HealthControllerTest {

    // MockMvc: gerçek HTTP sunucusu açmadan istek gönderip yanıtı doğrulamaya yarar.
    private final MockMvc mockMvc = MockMvcBuilders.standaloneSetup(new HealthController()).build();

    @Test
    void healthReturnsUp() throws Exception {
        mockMvc.perform(get("/api/v1/health"))
                .andExpect(status().isOk())                         // HTTP 200
                .andExpect(jsonPath("$.status").value("UP"));      // JSON gövdesinde status=UP
    }
}
