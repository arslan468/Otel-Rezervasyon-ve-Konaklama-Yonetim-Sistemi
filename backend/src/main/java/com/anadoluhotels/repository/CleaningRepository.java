package com.anadoluhotels.repository;

import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.common.DomainEnums.CleaningStatus;
import com.anadoluhotels.dto.CleaningDtos.CleaningTaskResponse;
import com.anadoluhotels.dto.CleaningDtos.HousekeeperResponse;

import static com.anadoluhotels.repository.ReservationQueryRepository.utc;
import static com.anadoluhotels.repository.ReservationQueryRepository.version;

/**
 * Temizlik işleri: listeleme ve durum güncelleme.
 *
 * NEDEN procedure değil düz UPDATE? Kurallar zaten tablo ve trigger düzeyinde:
 *   - CK_cleaning_tasks_assigned  : IN_PROGRESS/DONE için görevli zorunlu
 *   - CK_cleaning_tasks_completed : DONE <-> completed_at dolu
 *   - V008 tr_cleaning_tasks_room_status: DONE geri alınamaz (51003), görevli o otelin aktif kat
 *     görevlisi olmalı (51010), DONE olunca oda AVAILABLE.
 * UPDATE yine ProcedureExecutor.run içinde çalışır: SESSION_CONTEXT ayarlanır ve trigger'ın
 * THROW'u SqlErrorTranslator ile HTTP koduna çevrilir.
 *
 * İYİMSER KİLİTLEME: WHERE id = ? AND row_version = ? AND status = '...'. Etkilenen satır 0 ise
 * biri araya girmiştir; servis hangisi olduğunu (yok / sürüm / durum) tekrar okuyup söyler.
 *
 * BAĞLANTILAR: CleaningService, ProcedureExecutor, V002 cleaning_tasks, V008 trigger'ı,
 * V009 vw_room_operational_status (panodaki açık iş).
 */
@Repository
public class CleaningRepository {

    private final JdbcTemplate jdbc;
    private final ProcedureExecutor procedures;

    public CleaningRepository(JdbcTemplate jdbc, ProcedureExecutor procedures) {
        this.jdbc = jdbc;
        this.procedures = procedures;
    }

    private static final String SELECT = """
            SELECT ct.id, rt.hotel_id, ct.room_id, rm.room_number, ct.assigned_staff_id,
                   CONCAT(st.first_name, N' ', st.last_name) AS staff_name, ct.status, ct.notes,
                   ct.created_at, ct.started_at, ct.completed_at, ct.row_version
            FROM dbo.cleaning_tasks AS ct
            JOIN dbo.rooms          AS rm ON rm.id = ct.room_id
            JOIN dbo.room_types     AS rt ON rt.id = rm.room_type_id
            LEFT JOIN dbo.staff     AS st ON st.id = ct.assigned_staff_id
            """;

    /**
     * Otelin temizlik işleri. status null ise yalnızca AÇIK işler (PENDING + IN_PROGRESS) — ekranın
     * varsayılanı; DONE geçmişi büyüdükçe listeyi şişirmesin diye son 100 ile sınırlı.
     */
    public List<CleaningTaskResponse> list(int hotelId, CleaningStatus status) {
        if (status == null) {
            return jdbc.query(SELECT + "WHERE rt.hotel_id = ? AND ct.completed_at IS NULL ORDER BY ct.created_at",
                    CleaningRepository::row, hotelId);
        }
        return jdbc.query("SELECT TOP (100) * FROM (" + SELECT + "WHERE rt.hotel_id = ? AND ct.status = ?) AS x "
                + "ORDER BY x.created_at DESC", CleaningRepository::row, hotelId, status.name());
    }

    public Optional<CleaningTaskResponse> find(int taskId) {
        return jdbc.query(SELECT + "WHERE ct.id = ?", CleaningRepository::row, taskId).stream().findFirst();
    }

    /** PENDING -> IN_PROGRESS. @return etkilenen satır (0 = sürüm/durum uymadı). */
    public int start(int actorUserId, int taskId, int staffId, String version) {
        return update(actorUserId, """
                UPDATE dbo.cleaning_tasks
                SET status = 'IN_PROGRESS', assigned_staff_id = ?, started_at = SYSUTCDATETIME()
                WHERE id = ? AND row_version = ? AND status = 'PENDING'
                """, ps -> ps.setInt(1, staffId), taskId, version);
    }

    /** IN_PROGRESS -> DONE. notes null ise mevcut not korunur (COALESCE). */
    public int complete(int actorUserId, int taskId, String version, String notes) {
        return update(actorUserId, """
                UPDATE dbo.cleaning_tasks
                SET status = 'DONE', completed_at = SYSUTCDATETIME(), notes = COALESCE(?, notes)
                WHERE id = ? AND row_version = ? AND status = 'IN_PROGRESS'
                """, ps -> ps.setString(1, notes), taskId, version);   // setString(null) -> SQL NULL
    }

    /** Otelin aktif kat görevlileri (atama açılır listesi). */
    public List<HousekeeperResponse> housekeepers(int hotelId) {
        return jdbc.query("""
                SELECT id, CONCAT(first_name, N' ', last_name) AS full_name FROM dbo.staff
                WHERE hotel_id = ? AND job_title = 'HOUSEKEEPING' AND is_active = 1
                ORDER BY first_name, last_name
                """, (rs, i) -> new HousekeeperResponse(rs.getInt("id"), rs.getString("full_name")), hotelId);
    }

    /** İlk parametre tipine göre farklı bağlanır (görevli id int, not metin); bu küçük arayüz onu taşır. */
    @FunctionalInterface
    private interface FirstParam {
        void bind(PreparedStatement ps) throws SQLException;
    }

    private int update(int actorUserId, String sql, FirstParam first, int taskId, String version) {
        byte[] rowVersion = parseVersion(version);
        return procedures.run(actorUserId, con -> {
            try (PreparedStatement ps = con.prepareStatement(sql)) {
                first.bind(ps);
                ps.setInt(2, taskId);
                ps.setBytes(3, rowVersion);   // rowversion = binary(8)
                return ps.executeUpdate();
            }
        });
    }

    /**
     * "00000000000007D1" -> 8 bayt. Biçimsiz değer eşleşmez sayılır (boş dizi hiçbir satıra uymaz,
     * sonuç VERSION_CONFLICT olur); böylece istemci hatası 500'e dönüşmez.
     */
    static byte[] parseVersion(String version) {
        try {
            return HexFormat.of().parseHex(version);
        } catch (IllegalArgumentException ex) {
            return new byte[0];
        }
    }

    private static CleaningTaskResponse row(ResultSet rs, int i) throws SQLException {
        Integer staffId = rs.getObject("assigned_staff_id", Integer.class);
        return new CleaningTaskResponse(rs.getInt("id"), rs.getInt("hotel_id"), rs.getInt("room_id"),
                rs.getString("room_number"), staffId, staffId == null ? null : rs.getString("staff_name"),
                CleaningStatus.valueOf(rs.getString("status")), rs.getString("notes"),
                utc(rs.getTimestamp("created_at")), utc(rs.getTimestamp("started_at")),
                utc(rs.getTimestamp("completed_at")), version(rs.getBytes("row_version")));
    }
}
