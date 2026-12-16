package com.anadoluhotels.repository;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.anadoluhotels.dto.CatalogDtos;
import com.anadoluhotels.dto.ReceptionDtos.BillAdjustment;
import com.anadoluhotels.dto.ReceptionDtos.BillPayment;
import com.anadoluhotels.dto.ReceptionDtos.BillResponse;
import com.anadoluhotels.dto.ReceptionDtos.EventResponse;
import com.anadoluhotels.dto.ReceptionDtos.ExtraServiceOption;
import com.anadoluhotels.dto.ReceptionDtos.RoomStatusResponse;
import com.anadoluhotels.dto.ReceptionDtos.StayResponse;
import com.anadoluhotels.dto.ReceptionDtos.StayServiceResponse;

import static com.anadoluhotels.repository.ReservationQueryRepository.utc;

/**
 * Resepsiyon işlemlerinin veritabanı katmanı.
 *
 * YAZMALAR (hepsi procedure, ProcedureExecutor ile; kural ve transaction veritabanında):
 *   - checkIn      : V007 usp_check_in       -> CONFIRMED + oda bedeli ödenmiş + giriş günü + oda hazır.
 *                    stays satırı eklenir; V007 tr_stays_room_status odayı OCCUPIED yapar.
 *   - addService   : V007 usp_add_stay_service -> fiyat o anki extra_services.unit_price'tan kopyalanır.
 *   - voidService  : V007 usp_void_stay_service -> satır silinmez, VOID olur (iz kalır).
 *   - checkOut     : V008 usp_check_out      -> geç çıkış ücreti, kalan bakiye tahsilatı, COMPLETED,
 *                    erken çıkışta boşalan gecelerin kilidi silinir; trigger odayı CLEANING yapar ve
 *                    temizlik işi açar.
 *   - noShow       : V006 usp_mark_no_show   -> CONFIRMED -> NO_SHOW, gece kilitleri V003 ile boşalır.
 * OKUMALAR (düz SELECT):
 *   - events / rooms  : V009 view'ları, otel filtresiyle.
 *   - bill            : V008 usp_calculate_stay_total (toplamlar) + satır detayları.
 *   - stay            : stays satırı.
 *   - extraServices   : hizmet ekleme formu.
 *   - stayServiceHotel: hizmet iptalinde yetki kontrolü için satırın oteli.
 *
 * BAĞLANTILAR: ReceptionService, ProcedureExecutor, SqlErrorTranslator (51001..51010 -> HTTP).
 */
@Repository
public class ReceptionRepository {

    private final JdbcTemplate jdbc;
    private final ProcedureExecutor procedures;

    public ReceptionRepository(JdbcTemplate jdbc, ProcedureExecutor procedures) {
        this.jdbc = jdbc;
        this.procedures = procedures;
    }

    // ---------------------------------------------------------------- yazmalar (procedure)

    /** @return yeni stays.id (procedure'ün son SELECT'indeki stay_id). */
    public int checkIn(int actorUserId, int reservationId) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("ReservationId", reservationId);
        return first(procedures.queryProcedure(actorUserId, "dbo.usp_check_in", p, (rs, i) -> rs.getInt("stay_id")),
                "usp_check_in");
    }

    /** @return yeni stay_services.id. */
    public int addService(int actorUserId, int stayId, int extraServiceId, int quantity) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("StayId", stayId);
        p.put("ExtraServiceId", extraServiceId);
        p.put("Quantity", quantity);
        return first(procedures.queryProcedure(actorUserId, "dbo.usp_add_stay_service", p,
                (rs, i) -> rs.getInt("stay_service_id")), "usp_add_stay_service");
    }

    public void voidService(int actorUserId, int stayServiceId, String reason) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("StayServiceId", stayServiceId);
        p.put("Reason", reason);
        first(procedures.queryProcedure(actorUserId, "dbo.usp_void_stay_service", p,
                (rs, i) -> rs.getInt("stay_service_id")), "usp_void_stay_service");
    }

    /**
     * Check-out. Procedure sonunda SELECT * FROM fn_stay_bill(@StayId) döner; burada yalnızca
     * stay_id okunur, hesabın tamamı (satırlarıyla) bill(...) ile ayrıca okunur.
     */
    public void checkOut(int actorUserId, int stayId, boolean lateCheckout, String partsJson) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("StayId", stayId);
        p.put("LateCheckout", lateCheckout);   // bit: JDBC boolean -> 0/1
        p.put("PartsJson", partsJson);
        first(procedures.queryProcedure(actorUserId, "dbo.usp_check_out", p, (rs, i) -> rs.getInt("stay_id")),
                "usp_check_out");
    }

    public void noShow(int actorUserId, int reservationId, String reason) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("ReservationId", reservationId);
        p.put("Reason", reason);
        first(procedures.queryProcedure(actorUserId, "dbo.usp_mark_no_show", p,
                (rs, i) -> rs.getInt("reservation_id")), "usp_mark_no_show");
    }

    // ---------------------------------------------------------------- okumalar

    /** Bugünün girişleri ve çıkışları; planlanan saate göre sıralı (resepsiyonun gün planı). */
    public List<EventResponse> events(int hotelId) {
        return jdbc.query("""
                SELECT hotel_id, reservation_id, reservation_code, room_number, booker_name, event_type,
                       planned_at_utc, reservation_status
                FROM dbo.vw_today_arrivals_departures
                WHERE hotel_id = ?
                ORDER BY planned_at_utc, event_type, room_number
                """, (rs, i) -> new EventResponse(rs.getInt("hotel_id"), rs.getInt("reservation_id"),
                rs.getString("reservation_code"), rs.getString("room_number"), rs.getString("booker_name"),
                rs.getString("event_type"), utc(rs.getTimestamp("planned_at_utc")),
                ReservationStatus.valueOf(rs.getString("reservation_status"))), hotelId);
    }

    /** Oda panosu. getObject(..., Integer.class): NULL sütun 0 değil null olarak gelsin. */
    public List<RoomStatusResponse> rooms(int hotelId) {
        return jdbc.query("""
                SELECT room_id, room_number, floor_number, room_type_name, room_status, last_cleaned_at,
                       open_cleaning_task_id, open_cleaning_status, assigned_staff_id
                FROM dbo.vw_room_operational_status
                WHERE hotel_id = ?
                ORDER BY floor_number, room_number
                """, (rs, i) -> new RoomStatusResponse(rs.getInt("room_id"), rs.getString("room_number"),
                rs.getInt("floor_number"), rs.getString("room_type_name"),
                RoomStatus.valueOf(rs.getString("room_status")), utc(rs.getTimestamp("last_cleaned_at")),
                rs.getObject("open_cleaning_task_id", Integer.class), rs.getString("open_cleaning_status"),
                rs.getObject("assigned_staff_id", Integer.class)), hotelId);
    }

    /** Konaklama kaydı + oteli (yetki kontrolü) + oda numarası. */
    public Optional<StayResponse> stay(int stayId) {
        return jdbc.query("SELECT s.id, s.reservation_id, rt.hotel_id, rm.room_number, s.actual_check_in_at, "
                + "s.actual_check_out_at " + STAY_CHAIN + "WHERE s.id = ?", ReceptionRepository::stayRow, stayId)
                .stream().findFirst();
    }

    /** Rezervasyonun konaklaması (check-in sonrası yanıt için). UQ_stays_reservation: en fazla bir satır. */
    public Optional<StayResponse> stayByReservation(int reservationId) {
        return jdbc.query("SELECT s.id, s.reservation_id, rt.hotel_id, rm.room_number, s.actual_check_in_at, "
                + "s.actual_check_out_at " + STAY_CHAIN + "WHERE s.reservation_id = ?", ReceptionRepository::stayRow,
                reservationId).stream().findFirst();
    }

    /** Hizmet satırının oteli (iptal yetkisi için). */
    public Optional<Integer> stayServiceHotel(int stayServiceId) {
        return jdbc.query("SELECT rt.hotel_id FROM dbo.stay_services AS ss "
                + "JOIN dbo.stays AS s ON s.id = ss.stay_id " + RESERVATION_ROOM_CHAIN + "WHERE ss.id = ?",
                (rs, i) -> rs.getInt("hotel_id"), stayServiceId).stream().findFirst();
    }

    public Optional<StayServiceResponse> stayService(int stayServiceId) {
        return jdbc.query(SERVICE_SELECT + "WHERE ss.id = ?", ReceptionRepository::serviceRow, stayServiceId)
                .stream().findFirst();
    }

    public List<ExtraServiceOption> extraServices(int hotelId) {
        return jdbc.query("""
                SELECT id, code, name, unit_price FROM dbo.extra_services
                WHERE hotel_id = ? AND is_active = 1 ORDER BY name
                """, (rs, i) -> new ExtraServiceOption(rs.getInt("id"), rs.getString("code"), rs.getString("name"),
                CatalogDtos.money(rs.getBigDecimal("unit_price"))), hotelId);
    }

    /**
     * Hesap: toplamlar V008 dbo.usp_calculate_stay_total procedure'ünden, satırlar ilgili tablolardan.
     *
     * NEDEN procedure? Ödevin zorunlu 2. procedure'ü "bir konaklamanın toplam tutarını (sezon fiyatları
     * + ek hizmetler) hesaplayan prosedür"dür ve procedure'lerin API'den çağrılması istenir. Procedure
     * yetkiyi de kendisi denetler (fn_actor_can_act; 51007) ve içeride fn_stay_bill'i döndürür.
     * (17. güne kadar burada fn_stay_bill doğrudan SELECT ediliyordu; sonuç aynı, yol procedure oldu.)
     * Toplamları Java'da satırlardan yeniden hesaplamıyoruz: check-out procedure'ü de fn_stay_bill'e
     * göre karar verdiği için ekranda görünen bakiye ile procedure'ün beklediği bakiye hep aynıdır.
     * Konaklama yoksa procedure 51010 atar; servis bu metodu çağırmadan önce requireStay ile 404 verir.
     */
    public Optional<BillResponse> bill(int actorUserId, int stayId) {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("ActorUserId", actorUserId);
        p.put("StayId", stayId);
        List<BillResponse> rows = procedures.queryProcedure(actorUserId, "dbo.usp_calculate_stay_total", p, (rs, i) -> {
            int reservationId = rs.getInt("reservation_id");
            return new BillResponse(rs.getInt("stay_id"), reservationId,
                    CatalogDtos.money(rs.getBigDecimal("room_amount")),
                    CatalogDtos.money(rs.getBigDecimal("services_amount")),
                    CatalogDtos.money(rs.getBigDecimal("adjustments_amount")),
                    CatalogDtos.money(rs.getBigDecimal("total_amount")),
                    CatalogDtos.money(rs.getBigDecimal("charged_amount")),
                    CatalogDtos.money(rs.getBigDecimal("refunded_amount")),
                    CatalogDtos.money(rs.getBigDecimal("net_paid_amount")),
                    CatalogDtos.money(rs.getBigDecimal("balance_amount")),
                    null, null, null, null);   // satırlar aşağıda, ResultSet kapandıktan sonra eklenir
        });
        if (rows.isEmpty()) {
            return Optional.empty();
        }
        BillResponse b = rows.get(0);
        return Optional.of(new BillResponse(b.stayId(), b.reservationId(), b.roomAmount(), b.servicesAmount(),
                b.adjustmentsAmount(), b.totalAmount(), b.chargedAmount(), b.refundedAmount(), b.netPaidAmount(),
                b.balanceAmount(), nightLines(b.reservationId()), serviceLines(stayId), adjustmentLines(stayId),
                paymentLines(b.reservationId())));
    }

    private List<CatalogDtos.NightPrice> nightLines(int reservationId) {
        return jdbc.query("SELECT night_date, unit_price FROM dbo.reservation_nights WHERE reservation_id = ? "
                + "ORDER BY night_date", (rs, i) -> new CatalogDtos.NightPrice(rs.getDate("night_date").toLocalDate(),
                CatalogDtos.money(rs.getBigDecimal("unit_price"))), reservationId);
    }

    private List<StayServiceResponse> serviceLines(int stayId) {
        return jdbc.query(SERVICE_SELECT + "WHERE ss.stay_id = ? ORDER BY ss.served_at, ss.id",
                ReceptionRepository::serviceRow, stayId);
    }

    private List<BillAdjustment> adjustmentLines(int stayId) {
        return jdbc.query("SELECT code, description, amount FROM dbo.stay_adjustments WHERE stay_id = ? ORDER BY id",
                (rs, i) -> new BillAdjustment(rs.getString("code"), rs.getString("description"),
                        CatalogDtos.money(rs.getBigDecimal("amount"))), stayId);
    }

    private List<BillPayment> paymentLines(int reservationId) {
        return jdbc.query("""
                SELECT p.id, po.operation_type, p.entry_type, pm.code AS method_code, p.amount, p.created_at
                FROM dbo.payment_operations AS po
                JOIN dbo.payments           AS p  ON p.operation_id = po.id
                JOIN dbo.payment_methods    AS pm ON pm.id = p.payment_method_id
                WHERE po.reservation_id = ?
                ORDER BY p.created_at, p.id
                """, (rs, i) -> new BillPayment(rs.getInt("id"), rs.getString("operation_type"),
                rs.getString("entry_type"), rs.getString("method_code"), CatalogDtos.money(rs.getBigDecimal("amount")),
                utc(rs.getTimestamp("created_at"))), reservationId);
    }

    // ---------------------------------------------------------------- ortak SQL parçaları ve eşleyiciler

    // Konaklamanın oteli: stays -> reservations -> rooms -> room_types (otel sütunu yalnızca oda tipinde).
    private static final String RESERVATION_ROOM_CHAIN = """
            JOIN dbo.reservations AS r  ON r.id  = s.reservation_id
            JOIN dbo.rooms        AS rm ON rm.id = r.room_id
            JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
            """;
    private static final String STAY_CHAIN = "FROM dbo.stays AS s " + RESERVATION_ROOM_CHAIN;

    private static final String SERVICE_SELECT = """
            SELECT ss.id, ss.stay_id, ss.extra_service_id, es.name AS service_name, ss.quantity, ss.unit_price,
                   ss.quantity * ss.unit_price AS line_total, ss.status, ss.served_at
            FROM dbo.stay_services AS ss JOIN dbo.extra_services AS es ON es.id = ss.extra_service_id
            """;

    private static StayResponse stayRow(java.sql.ResultSet rs, int i) throws java.sql.SQLException {
        return new StayResponse(rs.getInt("id"), rs.getInt("reservation_id"), rs.getInt("hotel_id"),
                rs.getString("room_number"), utc(rs.getTimestamp("actual_check_in_at")),
                utc(rs.getTimestamp("actual_check_out_at")));
    }

    private static StayServiceResponse serviceRow(java.sql.ResultSet rs, int i) throws java.sql.SQLException {
        return new StayServiceResponse(rs.getInt("id"), rs.getInt("stay_id"), rs.getInt("extra_service_id"),
                rs.getString("service_name"), rs.getInt("quantity"), CatalogDtos.money(rs.getBigDecimal("unit_price")),
                CatalogDtos.money(rs.getBigDecimal("line_total")), rs.getString("status"),
                utc(rs.getTimestamp("served_at")));
    }

    /** Procedure hatasız bittiyse tam bir satır döner; dönmediyse sözleşme bozulmuştur (500). */
    private static <T> T first(List<T> rows, String procedure) {
        return rows.stream().findFirst()
                .orElseThrow(() -> new IllegalStateException(procedure + " sonuç döndürmedi"));
    }
}
