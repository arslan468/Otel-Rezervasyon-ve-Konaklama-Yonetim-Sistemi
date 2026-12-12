package com.anadoluhotels.repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.security.UserAccount;

/**
 * dbo.users / dbo.guests / dbo.staff tablolarına giriş ve kayıt için JDBC erişimi.
 *
 * NE YAPAR:
 *   - findByEmail / findById : kullanıcıyı personel/misafir bilgisiyle TEK sorguda getirir.
 *   - insertGuest / insertUser : kayıt (register) ve demo hesapları için satır ekler.
 *   - demo hesapları için yardımcı sorgular (bağlı kullanıcısı olmayan personel vb.).
 *
 * NEDEN JdbcTemplate (JPA değil)? Sorgular basit ve sabit; SQL'i açıkça görmek sözlü sınavda
 * "hangi tabloya hangi sorgu gidiyor?" sorusunu doğrudan cevaplar. "?" parametreleri
 * PreparedStatement'a bağlanır: kullanıcı girdisi SQL metnine eklenmez -> SQL injection olmaz.
 * NEDEN OUTPUT INSERTED.id? SQL Server'da eklenen satırın IDENTITY değerini aynı komutta
 * döndürür; ayrı bir "SELECT SCOPE_IDENTITY()" çağrısına gerek kalmaz.
 *
 * BAĞLANTILAR: V001 (users, guests, staff tabloları ve CHECK/UNIQUE kısıtları: UQ_users_email,
 * CK_users_role_link, UQ_guests_document), AuthService, CurrentUserService, DemoAccountInitializer.
 */
@Repository
public class UserAccountRepository {

    // users + staff + guests LEFT JOIN: misafirde staff satırı yok, personelde guest satırı yok.
    // active: kullanıcı aktif VE (personel yoksa ya da personel de aktifse).
    private static final String SELECT_ACCOUNT = """
            SELECT u.id, u.email, u.password_hash, u.role, u.guest_id, u.staff_id, s.hotel_id,
                   CASE WHEN u.is_active = 1 AND (s.id IS NULL OR s.is_active = 1) THEN 1 ELSE 0 END AS active,
                   CASE WHEN g.id IS NOT NULL THEN CONCAT(g.first_name, N' ', g.last_name)
                        WHEN s.id IS NOT NULL THEN CONCAT(s.first_name, N' ', s.last_name)
                        ELSE u.email END AS display_name
            FROM dbo.users AS u
            LEFT JOIN dbo.staff  AS s ON s.id = u.staff_id
            LEFT JOIN dbo.guests AS g ON g.id = u.guest_id
            """;

    private final JdbcTemplate jdbc;

    public UserAccountRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** E-posta zaten normalize (trim + küçük harf) gelmelidir; veritabanında da öyle saklanır. */
    public Optional<UserAccount> findByEmail(String email) {
        List<UserAccount> rows = jdbc.query(SELECT_ACCOUNT + " WHERE u.email = ?", UserAccountRepository::map, email);
        return rows.stream().findFirst();
    }

    public Optional<UserAccount> findById(int id) {
        List<UserAccount> rows = jdbc.query(SELECT_ACCOUNT + " WHERE u.id = ?", UserAccountRepository::map, id);
        return rows.stream().findFirst();
    }

    public boolean emailExists(String email) {
        Integer n = jdbc.queryForObject("SELECT COUNT(*) FROM dbo.users WHERE email = ?", Integer.class, email);
        return n != null && n > 0;
    }

    /** Aynı kimlik belgesiyle kayıtlı misafir var mı? (UQ_guests_document kısıtının önden kontrolü) */
    public boolean guestDocumentExists(String documentType, String documentCountry, String documentNumber) {
        Integer n = jdbc.queryForObject(
                "SELECT COUNT(*) FROM dbo.guests WHERE document_type = ? AND document_country = ? AND document_number = ?",
                Integer.class, documentType, documentCountry, documentNumber);
        return n != null && n > 0;
    }

    public int insertGuest(String firstName, String lastName, String documentType, String documentCountry,
                           String documentNumber, LocalDate birthDate, String phone, String email) {
        return jdbc.queryForObject("""
                INSERT INTO dbo.guests (first_name, last_name, document_type, document_country, document_number,
                                        birth_date, phone, email)
                OUTPUT INSERTED.id
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """, Integer.class,
                firstName, lastName, documentType, documentCountry, documentNumber, birthDate, phone, email);
    }

    /** Rol ile bağlantı uyumu (GUEST -> guestId, personel -> staffId) V001 CK_users_role_link ile de korunur. */
    public int insertUser(String email, String passwordHash, Role role, Integer guestId, Integer staffId) {
        return jdbc.queryForObject("""
                INSERT INTO dbo.users (email, password_hash, role, guest_id, staff_id)
                OUTPUT INSERTED.id
                VALUES (?, ?, ?, ?, ?)
                """, Integer.class, email, passwordHash, role.name(), guestId, staffId);
    }

    // ------------------------------------------------------------------------------------------
    // Demo hesapları (DemoAccountInitializer) için yardımcılar
    // ------------------------------------------------------------------------------------------

    /** Her otelin (kod sırasıyla) kullanıcı hesabı olmayan ilk aktif resepsiyon personeli. */
    public List<HotelStaff> firstFreeReceptionPerHotel() {
        return jdbc.query("""
                SELECT h.code, MIN(s.id) AS staff_id
                FROM dbo.hotels AS h
                JOIN dbo.staff  AS s ON s.hotel_id = h.id AND s.job_title = 'RECEPTION' AND s.is_active = 1
                WHERE NOT EXISTS (SELECT 1 FROM dbo.users u WHERE u.staff_id = s.id)
                GROUP BY h.code
                ORDER BY h.code
                """, (rs, i) -> new HotelStaff(rs.getString("code"), rs.getInt("staff_id")));
    }

    /**
     * Hesabı olmayan aktif bir genel müdür (MANAGER) personeli; yoksa yeni bir tane ekler.
     * Neden ekleme? seed/002'deki giriş yapamayan "sistem" hesabı mevcut genel müdüre bağlı ve
     * UX_users_staff bir personele tek hesap izni verir.
     */
    public int freeOrNewManagerStaff(LocalDate hireDate) {
        List<Integer> free = jdbc.queryForList("""
                SELECT TOP 1 s.id FROM dbo.staff s
                WHERE s.job_title = 'MANAGER' AND s.is_active = 1
                  AND NOT EXISTS (SELECT 1 FROM dbo.users u WHERE u.staff_id = s.id)
                ORDER BY s.id
                """, Integer.class);
        if (!free.isEmpty()) {
            return free.get(0);
        }
        return jdbc.queryForObject("""
                INSERT INTO dbo.staff (hotel_id, first_name, last_name, job_title, hire_date)
                OUTPUT INSERTED.id
                VALUES (NULL, N'Demo', N'Yönetici', 'MANAGER', ?)
                """, Integer.class, hireDate);
    }

    /** Demo misafir hesabı için: e-postası verilen ve henüz kullanıcısı olmayan misafir. */
    public Optional<Integer> guestWithoutUserByEmail(String email) {
        List<Integer> ids = jdbc.queryForList("""
                SELECT TOP 1 g.id FROM dbo.guests g
                WHERE g.email = ? AND NOT EXISTS (SELECT 1 FROM dbo.users u WHERE u.guest_id = g.id)
                ORDER BY g.id
                """, Integer.class, email);
        return ids.stream().findFirst();
    }

    /** Otel kodu + o otelin personel id'si. */
    public record HotelStaff(String hotelCode, int staffId) {
    }

    private static UserAccount map(ResultSet rs, int rowNum) throws SQLException {
        return new UserAccount(
                rs.getInt("id"),
                rs.getString("email"),
                rs.getString("password_hash"),
                Role.valueOf(rs.getString("role")),
                rs.getInt("active") == 1,
                (Integer) rs.getObject("guest_id"),      // getObject: NULL'u 0'a çevirmesin diye
                (Integer) rs.getObject("staff_id"),
                (Integer) rs.getObject("hotel_id"),
                rs.getString("display_name"));
    }
}
