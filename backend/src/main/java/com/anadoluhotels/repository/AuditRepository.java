package com.anadoluhotels.repository;

import static com.anadoluhotels.repository.ReservationQueryRepository.utc;

import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.dto.AuditDtos.AuditLogResponse;

/**
 * İşlem geçmişi (dbo.audit_logs) okuma. Yazma YOK: kayıtları yalnızca trigger'lar üretir (V004);
 * uygulamanın audit tablosuna yazma/silme yolu olmaması, geçmişin değiştirilemezliğini destekler.
 *
 * FİLTRELER (hepsi isteğe bağlı): tablo adı, kayıt id, işlemi yapan kullanıcı, zaman aralığı [from, to).
 * Zaman sınırları servis tarafında UTC Instant'a çevrilmiş gelir; sütun fonksiyona sokulmaz (sargable).
 * Sıralama id DESC: en yeni önce; id artan IDENTITY olduğu için occurred_at sırasıyla aynıdır.
 * BAĞLANTILAR: AuditService, AdminAuditController, V002 audit_logs, V004 trigger'ları.
 */
@Repository
public class AuditRepository {

    /** Arama ölçütleri; from/to UTC. */
    public record AuditFilter(String tableName, Integer recordId, Integer actorUserId, Instant from, Instant to) {
    }

    private final JdbcTemplate jdbc;

    public AuditRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public List<AuditLogResponse> search(AuditFilter f, int page, int size) {
        List<Object> args = new ArrayList<>();
        String where = where(f, args);
        args.add(page * size);
        args.add(size);
        return jdbc.query("""
                SELECT a.id, a.table_name, a.record_id, a.action, a.old_values, a.new_values, a.actor_user_id,
                       u.email AS actor_email, a.source, a.occurred_at
                FROM dbo.audit_logs AS a LEFT JOIN dbo.users AS u ON u.id = a.actor_user_id
                """ + where + "ORDER BY a.id DESC OFFSET ? ROWS FETCH NEXT ? ROWS ONLY",
                (rs, i) -> new AuditLogResponse(rs.getInt("id"), rs.getString("table_name"), rs.getInt("record_id"),
                        rs.getString("action"), rs.getString("old_values"), rs.getString("new_values"),
                        rs.getObject("actor_user_id", Integer.class), rs.getString("actor_email"),
                        rs.getString("source"), utc(rs.getTimestamp("occurred_at"))),
                args.toArray());
    }

    public long count(AuditFilter f) {
        List<Object> args = new ArrayList<>();
        Long n = jdbc.queryForObject("SELECT COUNT(*) FROM dbo.audit_logs AS a " + where(f, args), Long.class,
                args.toArray());
        return n == null ? 0 : n;
    }

    /** WHERE metni + değerler. Paket içi: testte kontrol edilir. */
    static String where(AuditFilter f, List<Object> args) {
        StringBuilder w = new StringBuilder("WHERE 1 = 1 ");
        if (f.tableName() != null) {
            w.append("AND a.table_name = ? ");
            args.add(f.tableName());
        }
        if (f.recordId() != null) {
            w.append("AND a.record_id = ? ");
            args.add(f.recordId());
        }
        if (f.actorUserId() != null) {
            w.append("AND a.actor_user_id = ? ");
            args.add(f.actorUserId());
        }
        if (f.from() != null) {
            w.append("AND a.occurred_at >= ? ");
            args.add(utcTimestamp(f.from()));
        }
        if (f.to() != null) {
            w.append("AND a.occurred_at < ? ");
            args.add(utcTimestamp(f.to()));
        }
        return w.toString();
    }

    /** Instant -> datetime2 (UTC duvar saati). utc(...)'nin tersi; JVM saat diliminden bağımsız. */
    static Timestamp utcTimestamp(Instant instant) {
        return Timestamp.valueOf(LocalDateTime.ofInstant(instant, ZoneOffset.UTC));
    }
}
