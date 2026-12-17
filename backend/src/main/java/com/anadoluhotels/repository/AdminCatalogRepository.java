package com.anadoluhotels.repository;

import static com.anadoluhotels.repository.ReservationQueryRepository.version;

import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.AdminCatalogDtos.ExtraServiceRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.ExtraServiceResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.HotelRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.HotelResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomTypeRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomTypeResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.SeasonPriceRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.SeasonPriceResponse;
import com.anadoluhotels.dto.CatalogDtos;

/**
 * Yönetici katalog tablolarının (otel, oda tipi, oda, sezon fiyatı, ek hizmet) okunması ve yazılması.
 *
 * YAZMA KALIBI (hepsi ProcedureExecutor.run içinde: SESSION_CONTEXT + hata çevirisi):
 *   - INSERT ... OUTPUT INSERTED.id INTO @ids + SELECT -> yeni id tek gidişte döner (bkz. insert()).
 *   - UPDATE ... WHERE id = ? AND row_version = ?  -> iyimser kilitleme; etkilenen satır 0 ise
 *     kayıt ya yok ya da başkası değiştirmiş; servis hangisi olduğunu ayırır (404 / 409).
 * Veritabanının ek kuralları burada tekrar yazılmaz, hataları SqlErrorTranslator çevirir:
 *   - UNIQUE ihlali (otel kodu, aynı otelde aynı oda tipi kodu, aynı tipte aynı oda no) -> 409 DUPLICATE
 *   - V004 tr_season_prices_validate: aynı oda tipinde çakışan aktif sezon -> 51006 (409 SEASON_OVERLAP)
 *   - V004 tr_rooms_validate: rezervasyonu olan odanın tipi/numarası değişmez -> 51010 (400)
 *
 * NEDEN oda durumu (status) güncelleme UPDATE'inde yok? OCCUPIED/CLEANING/AVAILABLE geçişlerinin
 * sahibi trigger'lar (docs/decisions.md 11 Aralık). Yönetici yalnızca bakım (MAINTENANCE) açıp
 * kapatabilir: setMaintenance, yalnızca AVAILABLE <-> MAINTENANCE geçişine izin veren koşullu UPDATE.
 *
 * BAĞLANTILAR: AdminCatalogService, ProcedureExecutor, V001 tabloları, V004 trigger'ları.
 */
@Repository
public class AdminCatalogRepository {

    private final JdbcTemplate jdbc;
    private final ProcedureExecutor procedures;

    public AdminCatalogRepository(JdbcTemplate jdbc, ProcedureExecutor procedures) {
        this.jdbc = jdbc;
        this.procedures = procedures;
    }

    // ================================================================= otel

    private static final String HOTEL_SELECT = """
            SELECT id, code, name, city, address, phone, contact_email, description, is_active, row_version
            FROM dbo.hotels
            """;

    public List<HotelResponse> hotels() {
        return jdbc.query(HOTEL_SELECT + "ORDER BY name", AdminCatalogRepository::hotelRow);
    }

    public Optional<HotelResponse> hotel(int id) {
        return jdbc.query(HOTEL_SELECT + "WHERE id = ?", AdminCatalogRepository::hotelRow, id).stream().findFirst();
    }

    public int insertHotel(int actor, HotelRequest r) {
        return insert(actor, """
                INSERT INTO dbo.hotels (code, name, city, address, phone, contact_email, description, is_active)
                OUTPUT INSERTED.id VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """, r.code(), r.name().strip(), r.city().strip(), r.address().strip(), r.phone().strip(),
                r.contactEmail().strip(), r.description().strip(), r.isActive());
    }

    public int updateHotel(int actor, int id, HotelRequest r) {
        return update(actor, """
                UPDATE dbo.hotels SET code = ?, name = ?, city = ?, address = ?, phone = ?, contact_email = ?,
                       description = ?, is_active = ?
                WHERE id = ? AND row_version = ?
                """, r.version(), r.code(), r.name().strip(), r.city().strip(), r.address().strip(), r.phone().strip(),
                r.contactEmail().strip(), r.description().strip(), r.isActive(), id);
    }

    // ================================================================= oda tipi

    private static final String ROOM_TYPE_SELECT = """
            SELECT id, hotel_id, code, name, capacity, description, base_price, is_active, row_version
            FROM dbo.room_types
            """;

    public List<RoomTypeResponse> roomTypes(int hotelId) {
        return jdbc.query(ROOM_TYPE_SELECT + "WHERE hotel_id = ? ORDER BY base_price, id",
                AdminCatalogRepository::roomTypeRow, hotelId);
    }

    public Optional<RoomTypeResponse> roomType(int id) {
        return jdbc.query(ROOM_TYPE_SELECT + "WHERE id = ?", AdminCatalogRepository::roomTypeRow, id).stream().findFirst();
    }

    public int insertRoomType(int actor, RoomTypeRequest r) {
        return insert(actor, """
                INSERT INTO dbo.room_types (hotel_id, code, name, capacity, description, base_price, is_active)
                OUTPUT INSERTED.id VALUES (?, ?, ?, ?, ?, ?, ?)
                """, r.hotelId(), r.code(), r.name().strip(), r.capacity(), r.description().strip(), r.basePrice(),
                r.isActive());
    }

    /** hotel_id güncellenmez: oda tipi başka otele taşınamaz (odaları ve rezervasyonları o otelde). */
    public int updateRoomType(int actor, int id, RoomTypeRequest r) {
        return update(actor, """
                UPDATE dbo.room_types SET code = ?, name = ?, capacity = ?, description = ?, base_price = ?, is_active = ?
                WHERE id = ? AND row_version = ?
                """, r.version(), r.code(), r.name().strip(), r.capacity(), r.description().strip(), r.basePrice(),
                r.isActive(), id);
    }

    // ================================================================= oda

    private static final String ROOM_SELECT = """
            SELECT rm.id, rt.hotel_id, rm.room_type_id, rt.name AS room_type_name, rm.room_number, rm.floor_number,
                   rm.opened_on, rm.status, rm.is_active, rm.row_version
            FROM dbo.rooms AS rm JOIN dbo.room_types AS rt ON rt.id = rm.room_type_id
            """;

    public List<RoomResponse> rooms(int hotelId) {
        return jdbc.query(ROOM_SELECT + "WHERE rt.hotel_id = ? ORDER BY rm.floor_number, rm.room_number",
                AdminCatalogRepository::roomRow, hotelId);
    }

    public Optional<RoomResponse> room(int id) {
        return jdbc.query(ROOM_SELECT + "WHERE rm.id = ?", AdminCatalogRepository::roomRow, id).stream().findFirst();
    }

    public int insertRoom(int actor, RoomRequest r) {
        return insert(actor, """
                INSERT INTO dbo.rooms (room_type_id, room_number, floor_number, opened_on, is_active)
                OUTPUT INSERTED.id VALUES (?, ?, ?, ?, ?)
                """, r.roomTypeId(), r.roomNumber().strip(), r.floorNumber(), java.sql.Date.valueOf(r.openedOn()),
                r.isActive());
    }

    public int updateRoom(int actor, int id, RoomRequest r) {
        return update(actor, """
                UPDATE dbo.rooms SET room_type_id = ?, room_number = ?, floor_number = ?, opened_on = ?, is_active = ?
                WHERE id = ? AND row_version = ?
                """, r.version(), r.roomTypeId(), r.roomNumber().strip(), r.floorNumber(),
                java.sql.Date.valueOf(r.openedOn()), r.isActive(), id);
    }

    /**
     * Bakım aç/kapat. Yalnızca AVAILABLE -> MAINTENANCE veya MAINTENANCE -> AVAILABLE; dolu ya da
     * temizlikteki oda bakıma alınamaz (WHERE status = ...). 0 satır: sürüm veya durum uymadı.
     */
    public int setMaintenance(int actor, int id, boolean maintenance, String version) {
        String from = maintenance ? "AVAILABLE" : "MAINTENANCE";
        String to = maintenance ? "MAINTENANCE" : "AVAILABLE";
        return update(actor, "UPDATE dbo.rooms SET status = ? WHERE status = ? AND id = ? AND row_version = ?",
                version, to, from, id);
    }

    // ================================================================= sezon fiyatı

    private static final String SEASON_SELECT = """
            SELECT id, room_type_id, name, start_date, end_date, nightly_price, is_active, row_version
            FROM dbo.season_prices
            """;

    public List<SeasonPriceResponse> seasonPrices(int roomTypeId) {
        return jdbc.query(SEASON_SELECT + "WHERE room_type_id = ? ORDER BY start_date",
                AdminCatalogRepository::seasonRow, roomTypeId);
    }

    public Optional<SeasonPriceResponse> seasonPrice(int id) {
        return jdbc.query(SEASON_SELECT + "WHERE id = ?", AdminCatalogRepository::seasonRow, id).stream().findFirst();
    }

    public int insertSeasonPrice(int actor, SeasonPriceRequest r) {
        return insert(actor, """
                INSERT INTO dbo.season_prices (room_type_id, name, start_date, end_date, nightly_price, is_active)
                OUTPUT INSERTED.id VALUES (?, ?, ?, ?, ?, ?)
                """, r.roomTypeId(), r.name().strip(), java.sql.Date.valueOf(r.startDate()),
                java.sql.Date.valueOf(r.endDate()), r.nightlyPrice(), r.isActive());
    }

    /**
     * room_type_id güncellenmez. Not: fiyat değişikliği MEVCUT rezervasyonları etkilemez; onların gece
     * fiyatı reservation_nights'ta saklıdır (snapshot). Yalnızca yeni aramalar yeni fiyatı görür.
     */
    public int updateSeasonPrice(int actor, int id, SeasonPriceRequest r) {
        return update(actor, """
                UPDATE dbo.season_prices SET name = ?, start_date = ?, end_date = ?, nightly_price = ?, is_active = ?
                WHERE id = ? AND row_version = ?
                """, r.version(), r.name().strip(), java.sql.Date.valueOf(r.startDate()),
                java.sql.Date.valueOf(r.endDate()), r.nightlyPrice(), r.isActive(), id);
    }

    // ================================================================= ek hizmet

    private static final String SERVICE_SELECT = """
            SELECT id, hotel_id, code, name, unit_price, is_active, row_version FROM dbo.extra_services
            """;

    public List<ExtraServiceResponse> extraServices(int hotelId) {
        return jdbc.query(SERVICE_SELECT + "WHERE hotel_id = ? ORDER BY name", AdminCatalogRepository::serviceRow, hotelId);
    }

    public Optional<ExtraServiceResponse> extraService(int id) {
        return jdbc.query(SERVICE_SELECT + "WHERE id = ?", AdminCatalogRepository::serviceRow, id).stream().findFirst();
    }

    public int insertExtraService(int actor, ExtraServiceRequest r) {
        return insert(actor, """
                INSERT INTO dbo.extra_services (hotel_id, code, name, unit_price, is_active)
                OUTPUT INSERTED.id VALUES (?, ?, ?, ?, ?)
                """, r.hotelId(), r.code(), r.name().strip(), r.unitPrice(), r.isActive());
    }

    /** Fiyat değişikliği eklenmiş hizmet satırlarını etkilemez (stay_services.unit_price snapshot). */
    public int updateExtraService(int actor, int id, ExtraServiceRequest r) {
        return update(actor, """
                UPDATE dbo.extra_services SET code = ?, name = ?, unit_price = ?, is_active = ?
                WHERE id = ? AND row_version = ?
                """, r.version(), r.code(), r.name().strip(), r.unitPrice(), r.isActive(), id);
    }

    // ================================================================= ortak yardımcılar

    /**
     * INSERT ... OUTPUT INSERTED.id: değerler sırayla bağlanır, yeni id döner.
     *
     * NEDEN "OUTPUT ... INTO @ids"? SQL Server, tablosunda etkin trigger olan bir INSERT'te
     * INTO'suz OUTPUT'a izin vermez (hata 334). rooms (tr_rooms_validate) ve season_prices
     * (tr_season_prices_validate) tablolarında trigger var; önceki hâliyle yeni oda ve yeni sezon
     * fiyatı eklemek 500 veriyordu (Gün 18'de Postman 05 yakaladı). Çözüm: id'yi önce bir tablo
     * değişkenine yaz, sonra oradan SELECT et. SET NOCOUNT ON, INSERT'in "1 satır etkilendi"
     * sayısını gizler; böylece executeQuery doğrudan son SELECT'in sonucunu okur.
     * Tüm katalog tabloları için aynı kalıp kullanılır; ileride bir tabloya trigger eklenirse bozulmaz.
     */
    private int insert(int actor, String sql, Object... values) {
        String batch = "SET NOCOUNT ON; DECLARE @ids TABLE (id int); "
                + sql.replace("OUTPUT INSERTED.id", "OUTPUT INSERTED.id INTO @ids")
                + "; SELECT id FROM @ids;";
        return procedures.run(actor, con -> {
            try (PreparedStatement ps = con.prepareStatement(batch)) {
                bind(ps, values);
                try (ResultSet rs = ps.executeQuery()) {
                    rs.next();
                    return rs.getInt(1);
                }
            }
        });
    }

    // ================================================================= silme (DELETE)

    /**
     * Fiziksel olarak silinebilen katalog kayıtları. Tablo adı kullanıcıdan gelmez, bu sabit
     * listeden seçilir; bu yüzden SQL'e metin olarak eklenmesi güvenlidir (injection yok).
     * Otel listede YOK: bütün kataloğun kökü, yalnızca pasifleştirilir. STAFF (personel) burada
     * ama StaffService üzerinden kullanılır: giriş hesabı (users.staff_id), check-in yapan personel
     * (stays) veya temizlik işi (cleaning_tasks) varsa FK yine 409 IN_USE ile engeller.
     */
    public enum Deletable {
        ROOM_TYPE("dbo.room_types"), ROOM("dbo.rooms"), SEASON_PRICE("dbo.season_prices"),
        EXTRA_SERVICE("dbo.extra_services"), STAFF("dbo.staff");

        final String table;

        Deletable(String table) {
            this.table = table;
        }
    }

    /**
     * Kaydı siler (ödevin "yönetici silebilecek" ve REST DELETE maddesi, 18. gün).
     *
     * NASIL GÜVENLİ? Silme yalnızca kayıt hiçbir yerde kullanılmıyorsa olur ve bunu Java değil
     * veritabanının yabancı anahtarları (FK) belirler: oda tipinin odası, odanın rezervasyonu,
     * sezon fiyatının gecesi (reservation_nights), hizmetin konaklama satırı varsa SQL Server
     * DELETE'i 547 hatasıyla reddeder. Bu hata burada 409 IN_USE'a çevrilir ve kullanıcıya
     * "pasifleştirin" denir. Böylece geçmiş rezervasyon ve raporlar asla bozulmaz.
     * Yanlışlıkla yeni oluşturulmuş, hiç kullanılmamış kayıtlar ise gerçekten silinebilir.
     * row_version koşulu: başkası arada değiştirdiyse 0 satır döner, servis 409 VERSION_CONFLICT verir.
     * @return silinen satır sayısı (0 veya 1)
     */
    public int delete(int actor, Deletable what, int id, String versionHex) {
        byte[] rowVersion = CleaningRepository.parseVersion(versionHex == null ? "" : versionHex);
        return procedures.run(actor, con -> {
            try (PreparedStatement ps = con.prepareStatement(
                    "DELETE FROM " + what.table + " WHERE id = ? AND row_version = ?")) {
                ps.setInt(1, id);
                ps.setBytes(2, rowVersion);
                return ps.executeUpdate();
            } catch (SQLException ex) {
                if (ex.getErrorCode() == 547) {   // 547: FK (veya CHECK) kısıtı ihlali
                    throw DomainException.conflict("IN_USE",
                            "Bu kayıt geçmiş veya açık işlemlerde kullanıldığı için silinemez; pasifleştirebilirsiniz.");
                }
                throw ex;
            }
        });
    }

    /**
     * Koşullu UPDATE. Son parametre (row_version) SQL'deki son "?" işaretine bağlanır; version
     * metni bayta çevrilir (biçimsizse boş dizi -> hiçbir satıra uymaz -> 409).
     * @return etkilenen satır sayısı (0 veya 1)
     */
    private int update(int actor, String sql, String versionHex, Object... values) {
        byte[] rowVersion = CleaningRepository.parseVersion(versionHex == null ? "" : versionHex);
        return procedures.run(actor, con -> {
            try (PreparedStatement ps = con.prepareStatement(sql)) {
                bind(ps, values);
                ps.setBytes(values.length + 1, rowVersion);
                return ps.executeUpdate();
            }
        });
    }

    /** Değer tiplerine göre bağlama; null burada beklenmez (zorunlu alanlar @NotNull ile geldi). */
    private static void bind(PreparedStatement ps, Object... values) throws SQLException {
        for (int i = 0; i < values.length; i++) {
            ps.setObject(i + 1, values[i]);
        }
    }

    // ================================================================= satır eşleyiciler

    private static HotelResponse hotelRow(ResultSet rs, int i) throws SQLException {
        return new HotelResponse(rs.getInt("id"), rs.getString("code"), rs.getString("name"), rs.getString("city"),
                rs.getString("address"), rs.getString("phone"), rs.getString("contact_email"),
                rs.getString("description"), rs.getBoolean("is_active"), version(rs.getBytes("row_version")));
    }

    private static RoomTypeResponse roomTypeRow(ResultSet rs, int i) throws SQLException {
        return new RoomTypeResponse(rs.getInt("id"), rs.getInt("hotel_id"), rs.getString("code"), rs.getString("name"),
                rs.getInt("capacity"), rs.getString("description"), CatalogDtos.money(rs.getBigDecimal("base_price")),
                rs.getBoolean("is_active"), version(rs.getBytes("row_version")));
    }

    private static RoomResponse roomRow(ResultSet rs, int i) throws SQLException {
        return new RoomResponse(rs.getInt("id"), rs.getInt("hotel_id"), rs.getInt("room_type_id"),
                rs.getString("room_type_name"), rs.getString("room_number"), rs.getInt("floor_number"),
                rs.getDate("opened_on").toLocalDate(), RoomStatus.valueOf(rs.getString("status")),
                rs.getBoolean("is_active"), version(rs.getBytes("row_version")));
    }

    private static SeasonPriceResponse seasonRow(ResultSet rs, int i) throws SQLException {
        return new SeasonPriceResponse(rs.getInt("id"), rs.getInt("room_type_id"), rs.getString("name"),
                rs.getDate("start_date").toLocalDate(), rs.getDate("end_date").toLocalDate(),
                CatalogDtos.money(rs.getBigDecimal("nightly_price")), rs.getBoolean("is_active"),
                version(rs.getBytes("row_version")));
    }

    private static ExtraServiceResponse serviceRow(ResultSet rs, int i) throws SQLException {
        return new ExtraServiceResponse(rs.getInt("id"), rs.getInt("hotel_id"), rs.getString("code"),
                rs.getString("name"), CatalogDtos.money(rs.getBigDecimal("unit_price")), rs.getBoolean("is_active"),
                version(rs.getBytes("row_version")));
    }
}
