package com.anadoluhotels.repository;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

/**
 * Demo ödeme ve iptal procedure çağrıları + sonuç ekranı için küçük okumalar.
 *
 * NE YAPAR:
 *   - pay     : V006 dbo.usp_pay_reservation(@ActorUserId, @ReservationId, @PartsJson).
 *               Procedure TEK transaction'da: payment_operations (ROOM_PAYMENT) + payments (CHARGE
 *               satırları) + reservations (CONFIRMED) + email_outbox. Sonunda
 *               SELECT reservation_id, status, confirmed_at, total_room_amount döner.
 *   - cancel  : V006 dbo.usp_cancel_reservation(@ActorUserId, @ReservationId, @Reason).
 *               Girişe 24 saatten fazla varsa %50 iade (REFUND satırları, bölünmüş ödemeye orantılı),
 *               rezervasyon CANCELLED; V003 trigger'ı gece kilitlerini boşaltır. Sonunda
 *               SELECT reservation_id, status, refund_amount döner. @RefundAmount OUTPUT
 *               parametresi bu yüzden ayrıca okunmaz (aynı değer sonuç kümesinde).
 *   - roomPaymentOperationId : ödeme işleminin numarası (dekontta "İşlem no").
 *   - netPaid : V009 vw_reservation_balance.net_paid_amount = CHARGE − REFUND toplamı.
 *
 * HATALAR: Procedure'ün THROW kodları ProcedureExecutor -> SqlErrorTranslator ile API koduna
 * çevrilir: 51002 -> 410 HOLD_EXPIRED, 51003 -> 409 INVALID_STATUS, 51004 -> 400
 * PAYMENT_AMOUNT_MISMATCH, 51007 -> 403, 51010 -> 400 VALIDATION_ERROR.
 *
 * BAĞLANTILAR: PaymentService, ProcedureExecutor (SESSION_CONTEXT -> V004 audit'te "kim ödedi"),
 * database/tests/07_payment_cancel_expire.sql (aynı procedure'lerin SQL testleri).
 */
@Repository
public class PaymentRepository {

    /** usp_pay_reservation sonucu. */
    public record PayRow(int reservationId, String status, Instant confirmedAt, BigDecimal totalRoomAmount) {
    }

    /** usp_cancel_reservation sonucu. */
    public record CancelRow(int reservationId, String status, BigDecimal refundAmount) {
    }

    private final JdbcTemplate jdbc;
    private final ProcedureExecutor procedures;

    public PaymentRepository(JdbcTemplate jdbc, ProcedureExecutor procedures) {
        this.jdbc = jdbc;
        this.procedures = procedures;
    }

    public PayRow pay(int actorUserId, int reservationId, String partsJson) {
        LinkedHashMap<String, Object> params = new LinkedHashMap<>();
        params.put("ActorUserId", actorUserId);
        params.put("ReservationId", reservationId);
        params.put("PartsJson", partsJson);   // nvarchar(max); içerik procedure'de OPENJSON ile okunur
        List<PayRow> rows = procedures.queryProcedure(actorUserId, "dbo.usp_pay_reservation", params,
                (rs, i) -> new PayRow(rs.getInt("reservation_id"), rs.getString("status"),
                        ReservationQueryRepository.utc(rs.getTimestamp("confirmed_at")),
                        rs.getBigDecimal("total_room_amount")));
        return rows.stream().findFirst()
                .orElseThrow(() -> new IllegalStateException("usp_pay_reservation sonuç döndürmedi"));
    }

    public CancelRow cancel(int actorUserId, int reservationId, String reason) {
        LinkedHashMap<String, Object> params = new LinkedHashMap<>();
        params.put("ActorUserId", actorUserId);
        params.put("ReservationId", reservationId);
        params.put("Reason", reason);
        List<CancelRow> rows = procedures.queryProcedure(actorUserId, "dbo.usp_cancel_reservation", params,
                (rs, i) -> new CancelRow(rs.getInt("reservation_id"), rs.getString("status"),
                        rs.getBigDecimal("refund_amount")));
        return rows.stream().findFirst()
                .orElseThrow(() -> new IllegalStateException("usp_cancel_reservation sonuç döndürmedi"));
    }

    public Integer roomPaymentOperationId(int reservationId) {
        // UNIQUE(reservation_id, operation_type) sayesinde en fazla bir satır.
        return jdbc.query("""
                SELECT id FROM dbo.payment_operations
                WHERE reservation_id = ? AND operation_type = 'ROOM_PAYMENT'
                """, (rs, i) -> rs.getInt("id"), reservationId).stream().findFirst().orElse(null);
    }

    public BigDecimal netPaid(int reservationId) {
        return jdbc.query("SELECT net_paid_amount FROM dbo.vw_reservation_balance WHERE reservation_id = ?",
                (rs, i) -> rs.getBigDecimal("net_paid_amount"), reservationId)
                .stream().findFirst().orElse(BigDecimal.ZERO);
    }
}
