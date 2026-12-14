package com.anadoluhotels.controller;

import java.time.LocalDate;
import java.util.List;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.dto.ReceptionDtos.AddServiceRequest;
import com.anadoluhotels.dto.ReceptionDtos.BillResponse;
import com.anadoluhotels.dto.ReceptionDtos.CheckoutRequest;
import com.anadoluhotels.dto.ReceptionDtos.CheckoutResult;
import com.anadoluhotels.dto.ReceptionDtos.EventResponse;
import com.anadoluhotels.dto.ReceptionDtos.ExtraServiceOption;
import com.anadoluhotels.dto.ReceptionDtos.ReasonRequest;
import com.anadoluhotels.dto.ReceptionDtos.RoomStatusResponse;
import com.anadoluhotels.dto.ReceptionDtos.StayResponse;
import com.anadoluhotels.dto.ReceptionDtos.StayServiceResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationSummary;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.ReceptionService;

import jakarta.validation.Valid;

/**
 * Resepsiyon uç noktaları. Hepsi /api/v1/reception altında: SecurityConfig yalnızca RECEPTION ve
 * ADMIN rolüne açar (misafir token'ı 403). Otel kapsamı ReceptionService.resolveHotel'de.
 *
 *   GET  /reception/events?hotelId=                     : bugünün girişleri/çıkışları (V009 view)
 *   GET  /reception/rooms?hotelId=                      : oda panosu (V009 view)
 *   GET  /reception/extra-services?hotelId=             : hizmet ekleme formu seçenekleri
 *   GET  /reception/reservations?hotelId=&code=&status=&fromDate=&toDate=&page=&size= : arama (sayfalı)
 *   GET  /reception/reservations/{id}/stay              : StayResponse; check-in yoksa 404 (14. gün, ekran için)
 *   POST /reception/reservations/{id}/check-in          : 201 StayResponse (V007 usp_check_in)
 *   POST /reception/reservations/{id}/no-show           : ReservationResponse (V006 usp_mark_no_show)
 *   POST /reception/stays/{id}/services                 : 201 StayServiceResponse (V007 usp_add_stay_service)
 *   POST /reception/stay-services/{id}/void             : StayServiceResponse (V007 usp_void_stay_service)
 *   GET  /reception/stays/{id}/bill                     : BillResponse (V008 fn_stay_bill)
 *   POST /reception/stays/{id}/check-out                : CheckoutResult (V008 usp_check_out)
 *
 * hotelId resepsiyon için isteğe bağlıdır (kendi oteli kullanılır), yönetici için zorunludur.
 * NEDEN iptal DELETE değil POST .../void? Satır silinmiyor; durum VOID oluyor ve gerekçe
 * isteniyor. DELETE gövdesi taşımak HTTP'de yaygın değil; "işlem" uç noktası daha açık.
 * BAĞLANTILAR: ReceptionService, CurrentUserService, SecurityConfig, ReceptionControllerTest.
 */
@RestController
@RequestMapping("/api/v1/reception")
public class ReceptionController {

    private final ReceptionService reception;
    private final CurrentUserService currentUser;

    public ReceptionController(ReceptionService reception, CurrentUserService currentUser) {
        this.reception = reception;
        this.currentUser = currentUser;
    }

    @GetMapping("/events")
    public List<EventResponse> events(@RequestParam(required = false) Integer hotelId) {
        return reception.todayEvents(currentUser.require(), hotelId);
    }

    @GetMapping("/rooms")
    public List<RoomStatusResponse> rooms(@RequestParam(required = false) Integer hotelId) {
        return reception.rooms(currentUser.require(), hotelId);
    }

    @GetMapping("/extra-services")
    public List<ExtraServiceOption> extraServices(@RequestParam(required = false) Integer hotelId) {
        return reception.extraServices(currentUser.require(), hotelId);
    }

    @GetMapping("/reservations")
    public PageResponse<ReservationSummary> search(
            @RequestParam(required = false) Integer hotelId,
            @RequestParam(required = false) String code,
            @RequestParam(required = false) ReservationStatus status,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fromDate,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate toDate,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return reception.searchReservations(currentUser.require(), hotelId, code, status, fromDate, toDate, page, size);
    }

    // Ekran rezervasyondan konaklamaya (hesap, check-out) geçerken stayId'yi buradan öğrenir.
    @GetMapping("/reservations/{id}/stay")
    public StayResponse stay(@PathVariable int id) {
        return reception.stayForReservation(currentUser.require(), id);
    }

    @PostMapping("/reservations/{id}/check-in")
    @ResponseStatus(HttpStatus.CREATED)   // yeni konaklama kaydı (stays satırı) oluşur
    public StayResponse checkIn(@PathVariable int id) {
        return reception.checkIn(currentUser.require(), id);
    }

    @PostMapping("/reservations/{id}/no-show")
    public ReservationResponse noShow(@PathVariable int id, @Valid @RequestBody ReasonRequest request) {
        return reception.noShow(currentUser.require(), id, request.reason());
    }

    @PostMapping("/stays/{id}/services")
    @ResponseStatus(HttpStatus.CREATED)
    public StayServiceResponse addService(@PathVariable int id, @Valid @RequestBody AddServiceRequest request) {
        return reception.addService(currentUser.require(), id, request.extraServiceId(), request.quantity());
    }

    @PostMapping("/stay-services/{id}/void")
    public StayServiceResponse voidService(@PathVariable int id, @Valid @RequestBody ReasonRequest request) {
        return reception.voidService(currentUser.require(), id, request.reason());
    }

    @GetMapping("/stays/{id}/bill")
    public BillResponse bill(@PathVariable int id) {
        return reception.bill(currentUser.require(), id);
    }

    @PostMapping("/stays/{id}/check-out")
    public CheckoutResult checkOut(@PathVariable int id, @Valid @RequestBody CheckoutRequest request) {
        return reception.checkOut(currentUser.require(), id, request);
    }
}
