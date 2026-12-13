package com.anadoluhotels.repository;

import java.math.BigDecimal;
import java.sql.Date;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.common.DomainEnums.DocumentType;
import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.dto.CatalogDtos;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.anadoluhotels.dto.ReservationDtos.Occupant;
import com.anadoluhotels.dto.ReservationDtos.PaymentMethodResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationSummary;

/**
 * Rezervasyon yazma (procedure) ve okuma (SELECT) sorguları.
 *
 * NE YAPAR:
 *   - createHold     : V005 dbo.usp_create_reservation_hold'u ProcedureExecutor ile çağırır.
 *                      Procedure; yetki (fn_actor_can_act), kapasite, tarih kuralları, boş oda seçimi
 *                      (sp_getapplock ile sıraya alınmış), reservations + reservation_nights yazımı ve
 *                      30 dakikalık ödeme süresini TEK transaction'da yapar. Son satırda
 *                      SELECT reservation_id, reservation_code, hold_expires_at, total_room_amount
 *                      döner; Java bu sonuç kümesini okur.
 *   - findAccess     : yetki kontrolü için en küçük bilgi (otel + rezervasyonu yapan misafir).
 *   - findDetail     : ayrıntı ekranı (otel/oda tipi adı, oda no, gece fiyatları, konaklayanlar).
 *   - guestReservations / countGuestReservations : "Rezervasyonlarım" sayfalı liste.
 *   - activePaymentMethods : ödeme ekranındaki seçenekler.
 *
 * NEDEN OUTPUT parametresi yerine sonuç kümesi? Procedure'lerimiz OUTPUT değerlerini ayrıca son
 * SELECT ile de döndürüyor (V005/V006). Böylece Java tarafında tek bir çağırma biçimi
 * (ProcedureExecutor.queryProcedure) yetiyor; CallableStatement + registerOutParameter gerekmiyor.
 *
 * TARİH/SAAT: Veritabanı UTC tutar (SYSUTCDATETIME). datetime2 değeri Timestamp olarak okunur ve
 * "yerel saat yok" kabulüyle UTC Instant'a çevrilir (utc(...) yardımcısı).
 *
 * BAĞLANTILAR: ReservationService, ProcedureExecutor, V002 tabloları, V005 procedure'ü,
 * V010 IX_reservations_booker_created indeksi (misafirin listesi bu indeksle okunur).
 */
@Repository
public class ReservationQueryRepository {

    /** Procedure'ün son SELECT'inden okunan rezervasyon özeti. */
    public record HoldResult(int reservationId, String reservationCode, Instant holdExpiresAt,
                             BigDecimal totalRoomAmount) {
    }

    /** Yetki kontrolünde kullanılan sahiplik bilgisi (fn_actor_can_act'in Java karşılığı için). */
    public record ReservationAccess(int reservationId, int hotelId, int bookerGuestId) {
    }

    /**
     * "Rezervasyonlarım" filtresi.
     * ACTIVE : henüz bitmemiş (PENDING ödeme bekliyor, CONFIRMED, CHECKED_IN).
     * PAST   : kapanmış (COMPLETED, CANCELLED, EXPIRED, NO_SHOW).
     * ALL    : hepsi.
     */
    public enum Scope { ACTIVE, PAST, ALL }

    // Ayrıntı ve liste sorgularının ortak FROM bloğu: rezervasyon -> oda -> oda tipi -> otel zinciri
    // (rezervasyonda hotel_id yok; 3NF gereği otel oda tipinden türetilir, docs/normalization.md).
    private static final String FROM_CHAIN = """
            FROM dbo.reservations AS r
            JOIN dbo.rooms        AS rm ON rm.id = r.room_id
            JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
            JOIN dbo.hotels       AS h  ON h.id  = rt.hotel_id
            """;

    private final JdbcTemplate jdbc;
    private final ProcedureExecutor procedures;

    public ReservationQueryRepository(JdbcTemplate jdbc, ProcedureExecutor procedures) {
        this.jdbc = jdbc;
        this.procedures = procedures;
    }

    public HoldResult createHold(int actorUserId, int bookerGuestId, int roomTypeId, LocalDate checkIn,
                                 LocalDate checkOut, int partySize) {
        // LinkedHashMap: parametreler EXEC metnine bu sırayla yazılır, değerler aynı sırayla bağlanır.
        LinkedHashMap<String, Object> params = new LinkedHashMap<>();
        params.put("ActorUserId", actorUserId);
        params.put("BookerGuestId", bookerGuestId);
        params.put("RoomTypeId", roomTypeId);
        params.put("CheckInDate", Date.valueOf(checkIn));
        params.put("CheckOutDate", Date.valueOf(checkOut));
        params.put("PartySize", partySize);
        List<HoldResult> rows = procedures.queryProcedure(actorUserId, "dbo.usp_create_reservation_hold", params,
                (rs, i) -> new HoldResult(rs.getInt("reservation_id"), rs.getString("reservation_code"),
                        utc(rs.getTimestamp("hold_expires_at")), rs.getBigDecimal("total_room_amount")));
        // Procedure hata vermeden bittiyse tam bir satır döner; dönmediyse sözleşme bozulmuştur.
        return rows.stream().findFirst()
                .orElseThrow(() -> new IllegalStateException("usp_create_reservation_hold sonuç döndürmedi"));
    }

    public Optional<ReservationAccess> findAccess(int reservationId) {
        return jdbc.query("""
                SELECT r.id, rt.hotel_id, r.booker_guest_id
                FROM dbo.reservations AS r
                JOIN dbo.rooms        AS rm ON rm.id = r.room_id
                JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
                WHERE r.id = ?
                """, (rs, i) -> new ReservationAccess(rs.getInt("id"), rs.getInt("hotel_id"),
                rs.getInt("booker_guest_id")), reservationId).stream().findFirst();
    }

    /**
     * Ayrıntı: ana satır + geceler + konaklayanlar (3 küçük sorgu, hepsi PK/FK indeksli).
     * serverTime burada null bırakılır; servis Clock'tan doldurur (test edilebilir zaman).
     */
    public Optional<ReservationResponse> findDetail(int reservationId) {
        List<NightPrice> nights = nights(reservationId);
        List<Occupant> occupants = occupants(reservationId);
        return jdbc.query("SELECT r.id, r.reservation_code, rt.hotel_id, h.name AS hotel_name, "
                + "rt.name AS room_type_name, r.check_in_date, r.check_out_date, r.party_size, r.status, "
                + "r.hold_expires_at, r.confirmed_at, r.created_at, r.row_version, rm.room_number, "
                + "(SELECT SUM(n.unit_price) FROM dbo.reservation_nights AS n WHERE n.reservation_id = r.id) AS room_amount "
                + FROM_CHAIN + "WHERE r.id = ?",
                (rs, i) -> new ReservationResponse(rs.getInt("id"), rs.getString("reservation_code"),
                        rs.getInt("hotel_id"), rs.getString("hotel_name"), rs.getString("room_type_name"),
                        rs.getDate("check_in_date").toLocalDate(), rs.getDate("check_out_date").toLocalDate(),
                        rs.getInt("party_size"), ReservationStatus.valueOf(rs.getString("status")),
                        CatalogDtos.money(rs.getBigDecimal("room_amount")),
                        utc(rs.getTimestamp("hold_expires_at")), null, utc(rs.getTimestamp("confirmed_at")),
                        utc(rs.getTimestamp("created_at")), nights, occupants,
                        version(rs.getBytes("row_version")), rs.getString("room_number")),
                reservationId).stream().findFirst();
    }

    /** Gece gece fiyat: rezervasyon anında yazılan snapshot (sezon fiyatı sonradan değişse de sabit). */
    public List<NightPrice> nights(int reservationId) {
        return jdbc.query("""
                SELECT night_date, unit_price FROM dbo.reservation_nights
                WHERE reservation_id = ? ORDER BY night_date
                """, (rs, i) -> new NightPrice(rs.getDate("night_date").toLocalDate(),
                CatalogDtos.money(rs.getBigDecimal("unit_price"))), reservationId);
    }

    /** Konaklayanlar sırayla (position). Henüz girilmediyse boş liste (11. gün PUT /occupants doldurur). */
    public List<Occupant> occupants(int reservationId) {
        return jdbc.query("""
                SELECT rg.position, g.first_name, g.last_name, g.document_type, g.document_country,
                       g.document_number, g.birth_date
                FROM dbo.reservation_guests AS rg JOIN dbo.guests AS g ON g.id = rg.guest_id
                WHERE rg.reservation_id = ? ORDER BY rg.position
                """, (rs, i) -> new Occupant(rs.getInt("position"), rs.getString("first_name"),
                rs.getString("last_name"), DocumentType.valueOf(rs.getString("document_type")),
                rs.getString("document_country"), rs.getString("document_number"),
                rs.getDate("birth_date").toLocalDate()), reservationId);
    }

    /**
     * Misafirin rezervasyonları, en yeni önce, sayfalı.
     * OFFSET/FETCH: SQL Server 2012+ sayfalama sözdizimi; ORDER BY zorunludur. r.id ikinci sıralama
     * anahtarı: aynı created_at değerli iki satırda sayfalar arası kayma/tekrar olmasın.
     */
    public List<ReservationSummary> guestReservations(int guestId, Scope scope, int page, int size) {
        return jdbc.query("SELECT r.id, r.reservation_code, rt.hotel_id, h.name AS hotel_name, "
                + "rt.name AS room_type_name, r.check_in_date, r.check_out_date, r.party_size, r.status, "
                + "(SELECT SUM(n.unit_price) FROM dbo.reservation_nights AS n WHERE n.reservation_id = r.id) AS room_amount "
                + FROM_CHAIN + "WHERE r.booker_guest_id = ? " + scopeFilter(scope)
                + "ORDER BY r.created_at DESC, r.id DESC OFFSET ? ROWS FETCH NEXT ? ROWS ONLY",
                ReservationQueryRepository::summary, guestId, page * size, size);
    }

    public long countGuestReservations(int guestId, Scope scope) {
        Long n = jdbc.queryForObject("SELECT COUNT(*) FROM dbo.reservations AS r WHERE r.booker_guest_id = ? "
                + scopeFilter(scope), Long.class, guestId);
        return n == null ? 0 : n;
    }

    /**
     * Resepsiyon arama listesi: bir otelin rezervasyonları, isteğe bağlı filtrelerle, sayfalı.
     *   code   : rezervasyon kodu ile başlayan (LIKE 'AH-12%'); kodun başından arandığı için
     *            UQ_reservations_code indeksi seek yapabilir.
     *   status : tek durum (enum: kullanıcı girdisi değil, sabit kümeden).
     *   from/to: giriş tarihi aralığı [from, to].
     * Filtreler SQL metnine yalnızca "AND ... = ?" kalıbı olarak eklenir; değerler hep "?" ile bağlanır.
     */
    public List<ReservationSummary> hotelReservations(HotelSearch q, int page, int size) {
        List<Object> args = new ArrayList<>();
        String where = hotelSearchWhere(q, args);
        args.add(page * size);
        args.add(size);
        return jdbc.query("SELECT r.id, r.reservation_code, rt.hotel_id, h.name AS hotel_name, "
                + "rt.name AS room_type_name, r.check_in_date, r.check_out_date, r.party_size, r.status, "
                + "(SELECT SUM(n.unit_price) FROM dbo.reservation_nights AS n WHERE n.reservation_id = r.id) AS room_amount "
                + FROM_CHAIN + where + "ORDER BY r.check_in_date DESC, r.id DESC OFFSET ? ROWS FETCH NEXT ? ROWS ONLY",
                ReservationQueryRepository::summary, args.toArray());
    }

    public long countHotelReservations(HotelSearch q) {
        List<Object> args = new ArrayList<>();
        String where = hotelSearchWhere(q, args);
        Long n = jdbc.queryForObject("SELECT COUNT(*) " + FROM_CHAIN + where, Long.class, args.toArray());
        return n == null ? 0 : n;
    }

    /** Resepsiyon arama ölçütleri. hotelId zorunlu, diğerleri null olabilir. */
    public record HotelSearch(int hotelId, String codePrefix, ReservationStatus status, LocalDate from, LocalDate to) {
    }

    /** WHERE metnini kurar ve değerleri args'a ekler. Paket içi: testte metin ve değerler kontrol edilir. */
    static String hotelSearchWhere(HotelSearch q, List<Object> args) {
        StringBuilder w = new StringBuilder("WHERE rt.hotel_id = ? ");
        args.add(q.hotelId());
        if (q.codePrefix() != null && !q.codePrefix().isBlank()) {
            // LIKE özel karakterleri (% _ [) kaçışlanır: kullanıcı "%" yazarsa tüm tabloyu taramasın.
            String safe = q.codePrefix().strip().replace("[", "[[]").replace("%", "[%]").replace("_", "[_]");
            w.append("AND r.reservation_code LIKE ? ");
            args.add(safe + "%");
        }
        if (q.status() != null) {
            w.append("AND r.status = ? ");
            args.add(q.status().name());
        }
        if (q.from() != null) {
            w.append("AND r.check_in_date >= ? ");
            args.add(Date.valueOf(q.from()));
        }
        if (q.to() != null) {
            w.append("AND r.check_in_date <= ? ");
            args.add(Date.valueOf(q.to()));
        }
        return w.toString();
    }

    public List<PaymentMethodResponse> activePaymentMethods() {
        return jdbc.query("SELECT code, name FROM dbo.payment_methods WHERE is_active = 1 ORDER BY id",
                (rs, i) -> new PaymentMethodResponse(rs.getString("code"), rs.getString("name")));
    }

    /**
     * Filtre metni SABİT listeden seçilir (enum), kullanıcı girdisi SQL'e girmez.
     * Paket içi: testte doğrudan kontrol edilir.
     */
    static String scopeFilter(Scope scope) {
        return switch (scope) {
            case ACTIVE -> "AND r.status IN ('PENDING', 'CONFIRMED', 'CHECKED_IN') ";
            case PAST -> "AND r.status IN ('COMPLETED', 'CANCELLED', 'EXPIRED', 'NO_SHOW') ";
            case ALL -> "";
        };
    }

    private static ReservationSummary summary(ResultSet rs, int i) throws SQLException {
        return new ReservationSummary(rs.getInt("id"), rs.getString("reservation_code"), rs.getInt("hotel_id"),
                rs.getString("hotel_name"), rs.getString("room_type_name"),
                rs.getDate("check_in_date").toLocalDate(), rs.getDate("check_out_date").toLocalDate(),
                rs.getInt("party_size"), ReservationStatus.valueOf(rs.getString("status")),
                CatalogDtos.money(rs.getBigDecimal("room_amount")));
    }

    /**
     * datetime2 (saat dilimi bilgisi yok, ama bizde hep UTC yazılır) -> Instant.
     * Timestamp.toInstant() JVM'in saat dilimini uygular; toLocalDateTime() ise değeri olduğu gibi
     * alır. Bu yüzden önce LocalDateTime, sonra UTC kabul edilerek Instant yapılır.
     */
    static Instant utc(Timestamp ts) {
        return ts == null ? null : ts.toLocalDateTime().toInstant(java.time.ZoneOffset.UTC);
    }

    /** rowversion (8 bayt) -> "00000000000007D1" biçiminde onaltılık metin. */
    static String version(byte[] rowVersion) {
        return rowVersion == null ? null : HexFormat.of().withUpperCase().formatHex(rowVersion);
    }
}
