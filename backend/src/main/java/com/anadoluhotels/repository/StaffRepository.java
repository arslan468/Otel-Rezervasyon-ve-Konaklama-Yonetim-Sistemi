package com.anadoluhotels.repository;

import static com.anadoluhotels.repository.ReservationQueryRepository.version;

import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Types;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.common.DomainEnums.JobTitle;
import com.anadoluhotels.dto.StaffDtos.StaffRequest;
import com.anadoluhotels.dto.StaffDtos.StaffResponse;

/**
 * Personel (dbo.staff) okuma/yazma.
 *
 * NE YAPAR:
 *   - list   : otel ve görev filtreli liste; LEFT JOIN users ile bağlı hesap (varsa) gösterilir.
 *   - insert / update : AdminCatalogRepository ile aynı kalıp (OUTPUT INSERTED.id, row_version koşulu).
 * Hesap açma (users INSERT) UserAccountRepository.insertUser ile yapılır; kayıt akışıyla aynı sorgu.
 * NULL değerler (MANAGER'ın oteli, boş telefon) setNull ile tip belirtilerek bağlanır.
 * BAĞLANTILAR: StaffService, ProcedureExecutor (audit bağlamı + hata çevirisi), V001 staff/users.
 */
@Repository
public class StaffRepository {

    private final JdbcTemplate jdbc;
    private final ProcedureExecutor procedures;

    public StaffRepository(JdbcTemplate jdbc, ProcedureExecutor procedures) {
        this.jdbc = jdbc;
        this.procedures = procedures;
    }

    private static final String SELECT = """
            SELECT s.id, s.hotel_id, s.first_name, s.last_name, s.job_title, s.phone, s.hire_date, s.is_active,
                   s.row_version, u.id AS user_id, u.email AS account_email
            FROM dbo.staff AS s LEFT JOIN dbo.users AS u ON u.staff_id = s.id
            """;

    /** Filtreler yalnızca verilince eklenir; değerler "?" ile bağlanır. */
    public List<StaffResponse> list(Integer hotelId, JobTitle jobTitle) {
        StringBuilder sql = new StringBuilder(SELECT).append("WHERE 1 = 1 ");
        List<Object> args = new ArrayList<>();
        if (hotelId != null) {
            sql.append("AND s.hotel_id = ? ");
            args.add(hotelId);
        }
        if (jobTitle != null) {
            sql.append("AND s.job_title = ? ");
            args.add(jobTitle.name());
        }
        sql.append("ORDER BY s.hotel_id, s.job_title, s.last_name, s.first_name");
        return jdbc.query(sql.toString(), StaffRepository::row, args.toArray());
    }

    public Optional<StaffResponse> find(int id) {
        return jdbc.query(SELECT + "WHERE s.id = ?", StaffRepository::row, id).stream().findFirst();
    }

    public int insert(int actor, StaffRequest r) {
        return procedures.run(actor, con -> {
            try (PreparedStatement ps = con.prepareStatement("""
                    INSERT INTO dbo.staff (hotel_id, first_name, last_name, job_title, phone, hire_date, is_active)
                    OUTPUT INSERTED.id VALUES (?, ?, ?, ?, ?, ?, ?)
                    """)) {
                bindCommon(ps, r);
                try (ResultSet rs = ps.executeQuery()) {
                    rs.next();
                    return rs.getInt(1);
                }
            }
        });
    }

    /** @return etkilenen satır (0: sürüm uymadı ya da kayıt yok). */
    public int update(int actor, int id, StaffRequest r) {
        byte[] rowVersion = CleaningRepository.parseVersion(r.version() == null ? "" : r.version());
        return procedures.run(actor, con -> {
            try (PreparedStatement ps = con.prepareStatement("""
                    UPDATE dbo.staff SET hotel_id = ?, first_name = ?, last_name = ?, job_title = ?, phone = ?,
                           hire_date = ?, is_active = ?
                    WHERE id = ? AND row_version = ?
                    """)) {
                bindCommon(ps, r);
                ps.setInt(8, id);
                ps.setBytes(9, rowVersion);
                return ps.executeUpdate();
            }
        });
    }

    /** INSERT ve UPDATE'in ilk 7 parametresi aynı sırada. */
    private static void bindCommon(PreparedStatement ps, StaffRequest r) throws SQLException {
        if (r.hotelId() == null) {
            ps.setNull(1, Types.INTEGER);
        } else {
            ps.setInt(1, r.hotelId());
        }
        ps.setString(2, r.firstName().strip());
        ps.setString(3, r.lastName().strip());
        ps.setString(4, r.jobTitle().name());
        ps.setString(5, r.phone() == null || r.phone().isBlank() ? null : r.phone().strip());
        ps.setDate(6, java.sql.Date.valueOf(r.hireDate()));
        ps.setBoolean(7, r.isActive());
    }

    private static StaffResponse row(ResultSet rs, int i) throws SQLException {
        return new StaffResponse(rs.getInt("id"), rs.getObject("hotel_id", Integer.class), rs.getString("first_name"),
                rs.getString("last_name"), JobTitle.valueOf(rs.getString("job_title")), rs.getString("phone"),
                rs.getDate("hire_date").toLocalDate(), rs.getBoolean("is_active"), version(rs.getBytes("row_version")),
                rs.getObject("user_id", Integer.class), rs.getString("account_email"));
    }
}
