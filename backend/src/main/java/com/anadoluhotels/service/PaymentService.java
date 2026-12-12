package com.anadoluhotels.service;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.dto.CatalogDtos;
import com.anadoluhotels.dto.PaymentDtos.CancelRequest;
import com.anadoluhotels.dto.PaymentDtos.CancellationResult;
import com.anadoluhotels.dto.PaymentDtos.PaymentPart;
import com.anadoluhotels.dto.PaymentDtos.PaymentRequest;
import com.anadoluhotels.dto.PaymentDtos.PaymentResult;
import com.anadoluhotels.repository.PaymentRepository;
import com.anadoluhotels.repository.PaymentRepository.CancelRow;
import com.anadoluhotels.repository.PaymentRepository.PayRow;
import com.anadoluhotels.security.UserAccount;

import tools.jackson.databind.ObjectMapper;

/**
 * Demo ödeme ve iptal iş akışı.
 *
 * NE YAPAR (ödeme):
 *   1) ReservationService.requireAccessible: rezervasyon yoksa veya kullanıcının değilse 404.
 *   2) Parçaları JSON'a çevirir: [{"methodCode":"CARD","amount":4000.00}, ...]
 *   3) usp_pay_reservation'ı çağırır (tutar kontrolü, süre kontrolü, durum geçişi orada).
 *   4) İşlem numarası ve net ödenen tutarı okuyup PaymentResult döner.
 * NE YAPAR (iptal): 1) aynı erişim kontrolü, 2) usp_cancel_reservation, 3) net ödenen tutar.
 *
 * NEDEN parçalar tek JSON parametresiyle gidiyor? T-SQL procedure'üne "liste" geçirmenin yolları:
 * tablo tipi parametre (TVP) veya JSON. TVP için JDBC'de SQLServerDataTable gerekir ve sürücüye
 * bağımlı kod olur; JSON ise düz metin parametredir ve procedure'de OPENJSON ... WITH (...) ile
 * tabloya çevrilir (V006). Değer yine "?" ile bağlanır; SQL metnine girmez (injection yok).
 *
 * NEDEN ödeme ve iptal ayrı @Transactional değil? Transaction sınırı procedure'ün içinde
 * (BEGIN TRAN ... COMMIT, SET XACT_ABORT ON). Sonraki iki okuma (işlem no, net ödenen) yalnızca
 * gösterim içindir; procedure commit ettikten sonra okunur, yazma yapmaz.
 *
 * İDEMPOTENTLİK: Aynı ödeme iki kez gelirse procedure ikinci çağrıda yeni tahsilat üretmez,
 * ilk sonucu (CONFIRMED) döner; iptal de aynı (zaten CANCELLED ise önceki iade tutarı).
 * idempotencyKey şimdilik yalnızca log'a yazılır (iz sürmek için); veritabanında ayrı sütun yok,
 * koruma UNIQUE(reservation_id, operation_type) kısıtında (docs/decisions.md).
 *
 * BAĞLANTILAR: PaymentController, ReservationService, PaymentRepository, V006, V009 vw_reservation_balance,
 * PaymentServiceTest.
 */
@Service
public class PaymentService {

    private static final Logger log = LoggerFactory.getLogger(PaymentService.class);

    private final ReservationService reservations;
    private final PaymentRepository payments;
    private final ObjectMapper json;

    public PaymentService(ReservationService reservations, PaymentRepository payments, ObjectMapper json) {
        this.reservations = reservations;
        this.payments = payments;
        this.json = json;
    }

    public PaymentResult pay(UserAccount actor, int reservationId, PaymentRequest req) {
        reservations.requireAccessible(actor, reservationId);
        log.info("Demo ödeme isteği rezervasyon={} kullanıcı={} anahtar={}", reservationId, actor.id(), req.idempotencyKey());
        PayRow row = payments.pay(actor.id(), reservationId, partsJson(req.parts()));
        return new PaymentResult(row.reservationId(), ReservationStatus.valueOf(row.status()),
                payments.roomPaymentOperationId(reservationId), CatalogDtos.money(row.totalRoomAmount()),
                CatalogDtos.money(payments.netPaid(reservationId)), row.confirmedAt(), true);
    }

    public CancellationResult cancel(UserAccount actor, int reservationId, CancelRequest req) {
        reservations.requireAccessible(actor, reservationId);
        log.info("İptal isteği rezervasyon={} kullanıcı={} anahtar={}", reservationId, actor.id(), req.idempotencyKey());
        CancelRow row = payments.cancel(actor.id(), reservationId, req.reason().strip());
        return new CancellationResult(row.reservationId(), ReservationStatus.valueOf(row.status()),
                CatalogDtos.money(row.refundAmount()), CatalogDtos.money(payments.netPaid(reservationId)), true);
    }

    /**
     * Parça listesini procedure'ün beklediği JSON'a çevirir. Alan adları V006'daki
     * OPENJSON WITH (methodCode '$.methodCode', amount '$.amount') ile birebir aynı olmalı.
     * Paket içi: testte üretilen metin kontrol edilir.
     */
    String partsJson(List<PaymentPart> parts) {
        List<Map<String, Object>> list = parts.stream().map(p -> {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("methodCode", p.methodCode());
            m.put("amount", p.amount());   // BigDecimal -> JSON sayı (4000.00), kayan nokta hatası yok
            return m;
        }).toList();
        return json.writeValueAsString(list);
    }
}
