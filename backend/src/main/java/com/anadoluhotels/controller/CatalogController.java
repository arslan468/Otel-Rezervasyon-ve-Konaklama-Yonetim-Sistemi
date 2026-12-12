package com.anadoluhotels.controller;

import java.time.LocalDate;
import java.util.List;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.dto.CatalogDtos.AvailabilityResponse;
import com.anadoluhotels.dto.CatalogDtos.HotelDetail;
import com.anadoluhotels.dto.CatalogDtos.HotelSummary;
import com.anadoluhotels.dto.CatalogDtos.RoomTypeResponse;
import com.anadoluhotels.service.CatalogService;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;

/**
 * Herkese açık (giriş gerektirmeyen) katalog uç noktaları — misafirin ilk gördüğü ekranlar.
 *
 *   GET /api/v1/hotels                      : aktif oteller
 *   GET /api/v1/hotels/{id}                 : otel ayrıntısı + olanaklar
 *   GET /api/v1/hotels/{id}/room-types      : otelin aktif oda tipleri
 *   GET /api/v1/availability?hotelId=&roomTypeId=&checkInDate=&checkOutDate=&partySize=
 *                                           : tarihlerde boş oda tipi, adet ve fiyat
 *
 * @Min/@Max: Spring'in yerleşik metot doğrulaması query parametrelerini de denetler (kişi sayısı
 * 1..10, V001 kapasite sınırıyla aynı). Tarihler ISO biçiminde (2026-12-20). Eksik/yanlış biçimli
 * parametre GlobalExceptionHandler'da 400 VALIDATION_ERROR olur.
 * BAĞLANTILAR: SecurityConfig (GET /hotels/**, GET /availability permitAll), CatalogService,
 * CatalogControllerTest. Frontend 9.–10. gün: otel listesi, otel sayfası ve arama formu.
 */
@RestController
@RequestMapping("/api/v1")
public class CatalogController {

    private final CatalogService catalog;

    public CatalogController(CatalogService catalog) {
        this.catalog = catalog;
    }

    @GetMapping("/hotels")
    public List<HotelSummary> hotels() {
        return catalog.hotels();
    }

    @GetMapping("/hotels/{id}")
    public HotelDetail hotel(@PathVariable int id) {
        return catalog.hotel(id);
    }

    @GetMapping("/hotels/{id}/room-types")
    public List<RoomTypeResponse> roomTypes(@PathVariable int id) {
        return catalog.roomTypes(id);
    }

    @GetMapping("/availability")
    public AvailabilityResponse availability(
            @RequestParam int hotelId,
            @RequestParam(required = false) Integer roomTypeId,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate checkInDate,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate checkOutDate,
            @RequestParam @Min(1) @Max(10) int partySize) {
        return catalog.availability(hotelId, roomTypeId, checkInDate, checkOutDate, partySize);
    }
}
