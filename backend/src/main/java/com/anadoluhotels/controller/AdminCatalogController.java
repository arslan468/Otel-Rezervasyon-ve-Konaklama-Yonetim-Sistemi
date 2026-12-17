package com.anadoluhotels.controller;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.dto.AdminCatalogDtos.ExtraServiceRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.ExtraServiceResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.HotelRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.HotelResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.MaintenanceRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomTypeRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.RoomTypeResponse;
import com.anadoluhotels.dto.AdminCatalogDtos.SeasonPriceRequest;
import com.anadoluhotels.dto.AdminCatalogDtos.SeasonPriceResponse;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.AdminCatalogService;

import jakarta.validation.Valid;

/**
 * Yönetici katalog uçları (/api/v1/admin/** yalnızca ADMIN).
 *
 *   GET  /admin/hotels                         POST /admin/hotels (201)        PUT /admin/hotels/{id}
 *   GET  /admin/hotels/{id}/room-types         POST /admin/room-types (201)    PUT /admin/room-types/{id}
 *   GET  /admin/hotels/{id}/rooms              POST /admin/rooms (201)         PUT /admin/rooms/{id}
 *   POST /admin/rooms/{id}/maintenance         : {maintenance:true|false, version}
 *   GET  /admin/room-types/{id}/season-prices  POST /admin/season-prices (201) PUT /admin/season-prices/{id}
 *   GET  /admin/hotels/{id}/extra-services     POST /admin/extra-services (201) PUT /admin/extra-services/{id}
 *   DELETE /admin/room-types/{id}, /admin/rooms/{id}, /admin/season-prices/{id},
 *          /admin/extra-services/{id}  ?version=...  -> 204 (kullanılıyorsa 409 IN_USE)
 *
 * Herkese açık katalogdan (CatalogController) farkı: pasif kayıtlar da listelenir ve her satırda
 * version vardır (düzenleme formu bunu PUT'ta geri gönderir).
 * SİLME KURALI: Hiç kullanılmamış kayıt gerçekten silinir (yanlış girilen kaydı temizlemek için).
 * Geçmiş rezervasyon/konaklamada kullanılmış kayıt FK yüzünden silinemez (409 IN_USE); onun
 * yerine isActive=false ile satıştan kaldırılır. Otel için DELETE yok: tüm kataloğun kökü.
 * BAĞLANTILAR: AdminCatalogService, SecurityConfig, AdminCatalogControllerTest.
 */
@RestController
@RequestMapping("/api/v1/admin")
public class AdminCatalogController {

    private final AdminCatalogService catalog;
    private final CurrentUserService currentUser;

    public AdminCatalogController(AdminCatalogService catalog, CurrentUserService currentUser) {
        this.catalog = catalog;
        this.currentUser = currentUser;
    }

    // ---------------------------------------------------------------- otel
    @GetMapping("/hotels")
    public List<HotelResponse> hotels() {
        return catalog.hotels();
    }

    @PostMapping("/hotels")
    @ResponseStatus(HttpStatus.CREATED)
    public HotelResponse createHotel(@Valid @RequestBody HotelRequest r) {
        return catalog.createHotel(currentUser.require(), r);
    }

    @PutMapping("/hotels/{id}")
    public HotelResponse updateHotel(@PathVariable int id, @Valid @RequestBody HotelRequest r) {
        return catalog.updateHotel(currentUser.require(), id, r);
    }

    // ---------------------------------------------------------------- oda tipi
    @GetMapping("/hotels/{hotelId}/room-types")
    public List<RoomTypeResponse> roomTypes(@PathVariable int hotelId) {
        return catalog.roomTypes(hotelId);
    }

    @PostMapping("/room-types")
    @ResponseStatus(HttpStatus.CREATED)
    public RoomTypeResponse createRoomType(@Valid @RequestBody RoomTypeRequest r) {
        return catalog.createRoomType(currentUser.require(), r);
    }

    @PutMapping("/room-types/{id}")
    public RoomTypeResponse updateRoomType(@PathVariable int id, @Valid @RequestBody RoomTypeRequest r) {
        return catalog.updateRoomType(currentUser.require(), id, r);
    }

    // ---------------------------------------------------------------- oda
    @GetMapping("/hotels/{hotelId}/rooms")
    public List<RoomResponse> rooms(@PathVariable int hotelId) {
        return catalog.rooms(hotelId);
    }

    @PostMapping("/rooms")
    @ResponseStatus(HttpStatus.CREATED)
    public RoomResponse createRoom(@Valid @RequestBody RoomRequest r) {
        return catalog.createRoom(currentUser.require(), r);
    }

    @PutMapping("/rooms/{id}")
    public RoomResponse updateRoom(@PathVariable int id, @Valid @RequestBody RoomRequest r) {
        return catalog.updateRoom(currentUser.require(), id, r);
    }

    @PostMapping("/rooms/{id}/maintenance")
    public RoomResponse maintenance(@PathVariable int id, @Valid @RequestBody MaintenanceRequest r) {
        return catalog.setMaintenance(currentUser.require(), id, r.maintenance(), r.version());
    }

    // ---------------------------------------------------------------- sezon fiyatı
    @GetMapping("/room-types/{roomTypeId}/season-prices")
    public List<SeasonPriceResponse> seasonPrices(@PathVariable int roomTypeId) {
        return catalog.seasonPrices(roomTypeId);
    }

    @PostMapping("/season-prices")
    @ResponseStatus(HttpStatus.CREATED)
    public SeasonPriceResponse createSeasonPrice(@Valid @RequestBody SeasonPriceRequest r) {
        return catalog.createSeasonPrice(currentUser.require(), r);
    }

    @PutMapping("/season-prices/{id}")
    public SeasonPriceResponse updateSeasonPrice(@PathVariable int id, @Valid @RequestBody SeasonPriceRequest r) {
        return catalog.updateSeasonPrice(currentUser.require(), id, r);
    }

    // ---------------------------------------------------------------- ek hizmet
    @GetMapping("/hotels/{hotelId}/extra-services")
    public List<ExtraServiceResponse> extraServices(@PathVariable int hotelId) {
        return catalog.extraServices(hotelId);
    }

    @PostMapping("/extra-services")
    @ResponseStatus(HttpStatus.CREATED)
    public ExtraServiceResponse createExtraService(@Valid @RequestBody ExtraServiceRequest r) {
        return catalog.createExtraService(currentUser.require(), r);
    }

    @PutMapping("/extra-services/{id}")
    public ExtraServiceResponse updateExtraService(@PathVariable int id, @Valid @RequestBody ExtraServiceRequest r) {
        return catalog.updateExtraService(currentUser.require(), id, r);
    }

    // ---------------------------------------------------------------- DELETE (18. gün)
    // Ödev "oda, oda tipi, sezon fiyatı, ek hizmet ... silebilecek" ve REST "GET/POST/PUT/DELETE" ister.
    // Silme yalnızca hiç kullanılmamış kayıtta olur (FK'ler karar verir); kullanılmışsa 409 IN_USE
    // ve kullanıcıya pasifleştirmesi söylenir (AdminCatalogRepository.delete).
    // version: GET'te okunan row_version; DELETE'in gövdesi olmadığı için sorgu parametresidir.
    // 204 No Content: silindi, döndürülecek kayıt kalmadı.

    @DeleteMapping("/room-types/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteRoomType(@PathVariable int id, @RequestParam String version) {
        catalog.deleteRoomType(currentUser.require(), id, version);
    }

    @DeleteMapping("/rooms/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteRoom(@PathVariable int id, @RequestParam String version) {
        catalog.deleteRoom(currentUser.require(), id, version);
    }

    @DeleteMapping("/season-prices/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteSeasonPrice(@PathVariable int id, @RequestParam String version) {
        catalog.deleteSeasonPrice(currentUser.require(), id, version);
    }

    @DeleteMapping("/extra-services/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteExtraService(@PathVariable int id, @RequestParam String version) {
        catalog.deleteExtraService(currentUser.require(), id, version);
    }
}
