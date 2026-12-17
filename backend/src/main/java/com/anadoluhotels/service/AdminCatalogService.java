package com.anadoluhotels.service;

import java.util.List;
import java.util.Optional;
import java.util.function.Supplier;

import org.springframework.stereotype.Service;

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
import com.anadoluhotels.repository.AdminCatalogRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * Yönetici katalog iş akışı: listele, ekle, güncelle (silme yok, pasifleştirme var).
 *
 * NE YAPAR:
 *   - create : INSERT, ardından eklenen satırı geri okuyup döner (sürüm dahil; form hemen düzenlenebilsin).
 *   - update : version zorunlu; koşullu UPDATE 0 satır etkilerse:
 *                kayıt yoksa 404, varsa 409 VERSION_CONFLICT (başkası değiştirmiş).
 *   - Bakım  : AVAILABLE <-> MAINTENANCE; 0 satırda sürüm aynıysa 409 INVALID_STATUS (oda dolu/temizlikte).
 *   - Sezon  : başlangıç < bitiş Java'da da kontrol edilir (CK_season_prices_dates ile aynı kural).
 *
 * YETKİ: URL kuralı /api/v1/admin/** yalnızca ADMIN (SecurityConfig). Katalog tüm zinciri ilgilendirdiği
 * için otel kapsamı yok; genel müdür dört otelin hepsini yönetir.
 * BAĞLANTILAR: AdminCatalogController, AdminCatalogRepository, AdminCatalogServiceTest.
 */
@Service
public class AdminCatalogService {

    private final AdminCatalogRepository catalog;

    public AdminCatalogService(AdminCatalogRepository catalog) {
        this.catalog = catalog;
    }

    // ---------------------------------------------------------------- otel
    public List<HotelResponse> hotels() {
        return catalog.hotels();
    }

    public HotelResponse createHotel(UserAccount a, HotelRequest r) {
        return found(catalog.hotel(catalog.insertHotel(a.id(), r)), "Otel");
    }

    public HotelResponse updateHotel(UserAccount a, int id, HotelRequest r) {
        requireVersion(r.version());
        return afterUpdate(catalog.updateHotel(a.id(), id, r), () -> catalog.hotel(id), "Otel");
    }

    // ---------------------------------------------------------------- oda tipi
    public List<RoomTypeResponse> roomTypes(int hotelId) {
        return catalog.roomTypes(hotelId);
    }

    public RoomTypeResponse createRoomType(UserAccount a, RoomTypeRequest r) {
        return found(catalog.roomType(catalog.insertRoomType(a.id(), r)), "Oda tipi");
    }

    public RoomTypeResponse updateRoomType(UserAccount a, int id, RoomTypeRequest r) {
        requireVersion(r.version());
        return afterUpdate(catalog.updateRoomType(a.id(), id, r), () -> catalog.roomType(id),
                "Oda tipi");
    }

    // ---------------------------------------------------------------- oda
    public List<RoomResponse> rooms(int hotelId) {
        return catalog.rooms(hotelId);
    }

    public RoomResponse createRoom(UserAccount a, RoomRequest r) {
        return found(catalog.room(catalog.insertRoom(a.id(), r)), "Oda");
    }

    public RoomResponse updateRoom(UserAccount a, int id, RoomRequest r) {
        requireVersion(r.version());
        return afterUpdate(catalog.updateRoom(a.id(), id, r), () -> catalog.room(id), "Oda");
    }

    public RoomResponse setMaintenance(UserAccount a, int id, boolean maintenance, String version) {
        int changed = catalog.setMaintenance(a.id(), id, maintenance, version);
        RoomResponse now = found(catalog.room(id), "Oda");
        if (changed == 1) {
            return now;
        }
        if (!now.version().equalsIgnoreCase(version)) {
            throw versionConflict("Oda");
        }
        throw DomainException.conflict("INVALID_STATUS", maintenance
                ? "Yalnızca boş (AVAILABLE) oda bakıma alınabilir; oda şu an " + now.status() + "."
                : "Oda bakımda değil (şu an " + now.status() + ").");
    }

    // ---------------------------------------------------------------- sezon fiyatı
    public List<SeasonPriceResponse> seasonPrices(int roomTypeId) {
        return catalog.seasonPrices(roomTypeId);
    }

    public SeasonPriceResponse createSeasonPrice(UserAccount a, SeasonPriceRequest r) {
        checkSeasonDates(r);
        return found(catalog.seasonPrice(catalog.insertSeasonPrice(a.id(), r)), "Sezon fiyatı");
    }

    public SeasonPriceResponse updateSeasonPrice(UserAccount a, int id, SeasonPriceRequest r) {
        requireVersion(r.version());
        checkSeasonDates(r);
        return afterUpdate(catalog.updateSeasonPrice(a.id(), id, r), () -> catalog.seasonPrice(id),
                "Sezon fiyatı");
    }

    // ---------------------------------------------------------------- ek hizmet
    public List<ExtraServiceResponse> extraServices(int hotelId) {
        return catalog.extraServices(hotelId);
    }

    public ExtraServiceResponse createExtraService(UserAccount a, ExtraServiceRequest r) {
        return found(catalog.extraService(catalog.insertExtraService(a.id(), r)), "Ek hizmet");
    }

    public ExtraServiceResponse updateExtraService(UserAccount a, int id, ExtraServiceRequest r) {
        requireVersion(r.version());
        return afterUpdate(catalog.updateExtraService(a.id(), id, r), () -> catalog.extraService(id),
                "Ek hizmet");
    }

    // ---------------------------------------------------------------- silme (18. gün)

    /**
     * DELETE uçlarının ortak kuralı. Kayıt kullanılıyorsa repository 409 IN_USE fırlatır.
     * 0 satır silindiyse: kayıt hâlâ varsa sürüm farkı (409 VERSION_CONFLICT), yoksa 404.
     * @param exists kaydın şu an var olup olmadığını okuyan sorgu
     */
    public void delete(UserAccount a, AdminCatalogRepository.Deletable what, int id, String version,
                       Supplier<Optional<?>> exists, String label) {
        requireVersion(version);
        if (catalog.delete(a.id(), what, id, version) == 0) {
            exists.get().orElseThrow(() -> DomainException.notFound(label + " bulunamadı."));
            throw versionConflict(label);
        }
    }

    public void deleteRoomType(UserAccount a, int id, String version) {
        delete(a, AdminCatalogRepository.Deletable.ROOM_TYPE, id, version, () -> catalog.roomType(id), "Oda tipi");
    }

    public void deleteRoom(UserAccount a, int id, String version) {
        delete(a, AdminCatalogRepository.Deletable.ROOM, id, version, () -> catalog.room(id), "Oda");
    }

    public void deleteSeasonPrice(UserAccount a, int id, String version) {
        delete(a, AdminCatalogRepository.Deletable.SEASON_PRICE, id, version, () -> catalog.seasonPrice(id), "Sezon fiyatı");
    }

    public void deleteExtraService(UserAccount a, int id, String version) {
        delete(a, AdminCatalogRepository.Deletable.EXTRA_SERVICE, id, version, () -> catalog.extraService(id), "Ek hizmet");
    }

    // ---------------------------------------------------------------- ortak

    /**
     * Koşullu UPDATE'in sonucunu yorumlar (tüm katalog tipleri için tek kural). Paket içi: test eder.
     * @param changed etkilenen satır sayısı
     * @param reload  güncel satırı okuyan sorgu
     */
    static <T> T afterUpdate(int changed, Supplier<Optional<T>> reload, String what) {
        T now = reload.get().orElseThrow(() -> DomainException.notFound(what + " bulunamadı."));
        if (changed == 0) {
            // Kayıt var ama koşul uymadı: tek olası sebep sürüm farkı.
            throw versionConflict(what);
        }
        return now;
    }

    private static <T> T found(Optional<T> row, String what) {
        return row.orElseThrow(() -> DomainException.notFound(what + " bulunamadı."));
    }

    private static void requireVersion(String version) {
        if (version == null || version.isBlank()) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Güncellemede version alanı zorunludur.");
        }
    }

    private static void checkSeasonDates(SeasonPriceRequest r) {
        if (!r.endDate().isAfter(r.startDate())) {
            throw DomainException.badRequest("INVALID_DATE_RANGE", "Sezon bitişi başlangıçtan sonra olmalıdır.");
        }
    }

    private static DomainException versionConflict(String what) {
        return DomainException.conflict("VERSION_CONFLICT",
                what + " siz düzenlerken başka biri tarafından değiştirildi; sayfayı yenileyip tekrar deneyin.");
    }
}
