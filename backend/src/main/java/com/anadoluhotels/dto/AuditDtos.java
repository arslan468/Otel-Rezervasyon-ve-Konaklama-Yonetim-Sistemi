package com.anadoluhotels.dto;

import java.time.Instant;

/**
 * İşlem geçmişi (audit log) yanıt kaydı.
 *
 * NE TAŞIR: V002 dbo.audit_logs satırı + işlemi yapanın e-postası.
 *   - tableName/recordId : hangi tablonun hangi kaydı (ör. reservations / 101)
 *   - action             : INSERT / UPDATE / DELETE
 *   - oldValues/newValues: değişiklik öncesi/sonrası değerler, JSON METNİ olarak (V004 trigger'ları
 *                          FOR JSON PATH ile üretir). Frontend JSON.parse ile açıp farkı gösterir.
 *   - source             : API (HTTP isteği), JOB (zamanlanmış iş), SEED (demo veri), DATABASE (elle SQL)
 *   - actorEmail         : işlemi yapan kullanıcı; JOB/SEED/DATABASE kayıtlarında null.
 * BAĞLANTILAR: AdminAuditController, AuditRepository, V004 tr_*_audit trigger'ları, ProcedureExecutor.
 */
public final class AuditDtos {

    private AuditDtos() {
    }

    public record AuditLogResponse(int id, String tableName, int recordId, String action, String oldValues,
                                   String newValues, Integer actorUserId, String actorEmail, String source,
                                   Instant occurredAt) {
    }
}
