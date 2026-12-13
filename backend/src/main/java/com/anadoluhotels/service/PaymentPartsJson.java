package com.anadoluhotels.service;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.stereotype.Component;

import com.anadoluhotels.dto.PaymentDtos.PaymentPart;

import tools.jackson.databind.ObjectMapper;

/**
 * Ödeme parçalarını procedure'lerin beklediği JSON metnine çeviren ortak yardımcı.
 *
 * NE YAPAR: [{"methodCode":"CARD","amount":4000.00}, ...] üretir. Alan adları V006
 * usp_pay_reservation ve V008 usp_check_out içindeki
 * OPENJSON(@PartsJson) WITH (methodCode '$.methodCode', amount '$.amount') ile birebir aynıdır.
 *
 * NEDEN ayrı sınıf? 10. günde bu kod PaymentService içindeydi; 11. günde check-out
 * (ReceptionService) da aynı biçimi kullanınca tek yere taşındı. İki procedure'ün JSON sözleşmesi
 * değişirse yalnızca burası değişir.
 * NEDEN BigDecimal? JSON'a 4000.00 diye tam yazılır; double kullansaydık 0.1 + 0.2 gibi kayan
 * nokta hataları tutarı kuruş kaydırabilirdi ve procedure 51004 (tutar eşit değil) verirdi.
 *
 * BAĞLANTILAR: PaymentService (demo ödeme), ReceptionService (check-out kalan bakiye ödemesi),
 * PaymentPartsJsonTest.
 */
@Component
public class PaymentPartsJson {

    private final ObjectMapper json;

    public PaymentPartsJson(ObjectMapper json) {
        this.json = json;
    }

    /** Boş liste "[]" olur; check-out'ta bakiye 0 ise procedure parça beklemez. */
    public String toJson(List<PaymentPart> parts) {
        List<Map<String, Object>> list = parts.stream().map(p -> {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("methodCode", p.methodCode());
            m.put("amount", p.amount());
            return m;
        }).toList();
        return json.writeValueAsString(list);
    }
}
