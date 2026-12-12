package com.anadoluhotels.repository;

import java.sql.Date;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import com.anadoluhotels.dto.CatalogDtos;
import com.anadoluhotels.dto.CatalogDtos.Amenity;
import com.anadoluhotels.dto.CatalogDtos.HotelDetail;
import com.anadoluhotels.dto.CatalogDtos.HotelSummary;
import com.anadoluhotels.dto.CatalogDtos.NightPrice;
import com.anadoluhotels.dto.CatalogDtos.RoomTypeResponse;

/**
 * Herkese açık katalog okumaları (oteller, olanaklar, oda tipleri) ve müsaitlik procedure'ü.
 *
 * NE YAPAR:
 *   - activeHotels / hotelDetail / amenities / activeRoomTypes : V001 tablolarından düz SELECT.
 *     Yalnızca is_active = 1 kayıtlar: pasifleştirilmiş otel/tip dışarıya görünmez.
 *   - availableRooms : V005 dbo.usp_find_available_rooms'u ProcedureExecutor ile çağırır
 *     (tarih/kişi doğrulaması, kilit tablosuna göre boş oda ve sezon fiyatı procedure'de).
 *   - nightPrices    : V005 dbo.fn_night_prices(@tip, @giriş, @çıkış): gece gece fiyat; arama
 *     ekranında gösterilen fiyat ile rezervasyona yazılan fiyat AYNI fonksiyondan gelir.
 *
 * NEDEN müsaitlik iş kuralını Java'da tekrar yazmıyoruz? Kural (kilitler, süresi dolmuş
 * blokajlar, bakımdaki oda, kapasite) veritabanında tek yerde; Java sadece sonucu gruplar.
 * BAĞLANTILAR: CatalogService, ProcedureExecutor, V001, V005, CatalogControllerTest.
 */
@Repository
public class CatalogQueryRepository {

    private final JdbcTemplate jdbc;
    private final ProcedureExecutor procedures;

    public CatalogQueryRepository(JdbcTemplate jdbc, ProcedureExecutor procedures) {
        this.jdbc = jdbc;
        this.procedures = procedures;
    }

    public List<HotelSummary> activeHotels() {
        return jdbc.query("""
                SELECT id, code, name, city FROM dbo.hotels WHERE is_active = 1 ORDER BY name
                """, (rs, i) -> new HotelSummary(rs.getInt("id"), rs.getString("code"), rs.getString("name"),
                rs.getString("city"), null, null, 0));
    }

    public Optional<HotelDetail> hotelDetail(int hotelId) {
        List<HotelDetail> rows = jdbc.query("""
                SELECT id, code, name, city, address, phone, contact_email, description, timezone,
                       CONVERT(varchar(5), check_in_time, 108)  AS check_in,    -- 'HH:mm'
                       CONVERT(varchar(5), check_out_time, 108) AS check_out
                FROM dbo.hotels WHERE id = ? AND is_active = 1
                """, (rs, i) -> new HotelDetail(rs.getInt("id"), rs.getString("code"), rs.getString("name"),
                rs.getString("city"), null, null, 0, rs.getString("address"), rs.getString("phone"),
                rs.getString("contact_email"), rs.getString("description"), rs.getString("timezone"),
                rs.getString("check_in"), rs.getString("check_out"), amenities(hotelId), List.of()), hotelId);
        return rows.stream().findFirst();
    }

    /** Otelin aktif olanakları (çoktan çoğa: hotel_amenities ara tablosu üzerinden). */
    public List<Amenity> amenities(int hotelId) {
        return jdbc.query("""
                SELECT a.id, a.code, a.name, a.icon_key
                FROM dbo.hotel_amenities ha JOIN dbo.amenities a ON a.id = ha.amenity_id
                WHERE ha.hotel_id = ? AND a.is_active = 1
                ORDER BY a.name
                """, (rs, i) -> new Amenity(rs.getInt("id"), rs.getString("code"), rs.getString("name"),
                rs.getString("icon_key")), hotelId);
    }

    public List<RoomTypeResponse> activeRoomTypes(int hotelId) {
        return jdbc.query("""
                SELECT id, hotel_id, code, name, capacity, description, base_price
                FROM dbo.room_types WHERE hotel_id = ? AND is_active = 1
                ORDER BY base_price, id
                """, (rs, i) -> new RoomTypeResponse(rs.getInt("id"), rs.getInt("hotel_id"), rs.getString("code"),
                rs.getString("name"), rs.getInt("capacity"), rs.getString("description"),
                CatalogDtos.money(rs.getBigDecimal("base_price"))), hotelId);
    }

    /** usp_find_available_rooms'un bir satırı: boş bir fiziksel oda ve tipinin toplam oda bedeli. */
    public record AvailableRoom(int roomId, int roomTypeId, java.math.BigDecimal totalRoomAmount) {
    }

    public List<AvailableRoom> availableRooms(int hotelId, Integer roomTypeId, LocalDate checkIn, LocalDate checkOut,
                                              int partySize) {
        LinkedHashMap<String, Object> params = new LinkedHashMap<>();
        params.put("HotelId", hotelId);
        params.put("RoomTypeId", roomTypeId);
        params.put("CheckInDate", Date.valueOf(checkIn));
        params.put("CheckOutDate", Date.valueOf(checkOut));
        params.put("PartySize", partySize);
        // Public arama: actor yok (null). Procedure 51010/51005 atarsa SqlErrorTranslator 400'e çevirir.
        return procedures.queryProcedure(null, "dbo.usp_find_available_rooms", params,
                (rs, i) -> new AvailableRoom(rs.getInt("room_id"), rs.getInt("room_type_id"),
                        rs.getBigDecimal("total_room_amount")));
    }

    public List<NightPrice> nightPrices(int roomTypeId, LocalDate checkIn, LocalDate checkOut) {
        return jdbc.query("""
                SELECT night_date, unit_price FROM dbo.fn_night_prices(?, ?, ?) ORDER BY night_date
                """, (rs, i) -> new NightPrice(rs.getDate("night_date").toLocalDate(),
                CatalogDtos.money(rs.getBigDecimal("unit_price"))),
                roomTypeId, Date.valueOf(checkIn), Date.valueOf(checkOut));
    }
}
