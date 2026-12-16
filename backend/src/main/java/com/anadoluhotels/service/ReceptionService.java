package com.anadoluhotels.service;

import java.time.LocalDate;
import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainEnums.ReservationStatus;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainEnums.RoomStatus;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.ReceptionDtos.BillResponse;
import com.anadoluhotels.dto.ReceptionDtos.CheckoutRequest;
import com.anadoluhotels.dto.ReceptionDtos.CheckoutResult;
import com.anadoluhotels.dto.ReceptionDtos.EventResponse;
import com.anadoluhotels.dto.ReceptionDtos.ExtraServiceOption;
import com.anadoluhotels.dto.ReceptionDtos.RoomStatusResponse;
import com.anadoluhotels.dto.ReceptionDtos.StayResponse;
import com.anadoluhotels.dto.ReceptionDtos.StayServiceResponse;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationSummary;
import com.anadoluhotels.repository.ReceptionRepository;
import com.anadoluhotels.repository.ReservationQueryRepository;
import com.anadoluhotels.repository.ReservationQueryRepository.HotelSearch;
import com.anadoluhotels.security.UserAccount;

/**
 * Resepsiyonun günlük iş akışı: gün planı, oda panosu, check-in, ek hizmet, hesap, check-out, no-show.
 *
 * OTEL KAPSAMI (resolveHotel):
 *   - RECEPTION her zaman KENDİ otelinde çalışır (staff.hotel_id). Başka otel istenirse 403.
 *   - ADMIN (genel müdür) tüm otelleri görebilir ama hangi oteli istediğini hotelId ile söylemelidir;
 *     yoksa 400. Böylece tek bir listede dört otelin odaları karışmaz.
 *
 * KONAKLAMA ERİŞİMİ (requireStay): konaklama yoksa veya başka otelinse 404 (rezervasyonlardaki
 * IDOR kuralıyla aynı). Yazmalarda procedure'ler fn_actor_can_act ile AYRICA kontrol eder (51007).
 *
 * NEDEN iş kuralları burada değil? "Ödenmeden check-in olmaz", "çıkış yapılmış konaklamaya hizmet
 * eklenmez", "geç çıkışta yarın gelecek misafir varsa izin yok" gibi kurallar procedure'lerde;
 * aynı kural SSMS'ten yapılan işlemde de geçerli olsun diye (docs/decisions.md 11 Aralık).
 * Servis yalnızca kimin hangi otelde olduğunu ve yanıtın biçimini belirler.
 *
 * BAĞLANTILAR: ReceptionController, ReceptionRepository, ReservationService (no-show yanıtı),
 * PaymentPartsJson (check-out ödemesi), ReceptionServiceTest.
 */
@Service
public class ReceptionService {

    private static final Logger log = LoggerFactory.getLogger(ReceptionService.class);

    private final ReceptionRepository reception;
    private final ReservationService reservations;
    private final PaymentPartsJson partsJson;
    private final ReservationQueryRepository reservationQueries;

    public ReceptionService(ReceptionRepository reception, ReservationService reservations, PaymentPartsJson partsJson,
                            ReservationQueryRepository reservationQueries) {
        this.reception = reception;
        this.reservations = reservations;
        this.partsJson = partsJson;
        this.reservationQueries = reservationQueries;
    }

    public List<EventResponse> todayEvents(UserAccount actor, Integer hotelId) {
        return reception.events(resolveHotel(actor, hotelId));
    }

    public List<RoomStatusResponse> rooms(UserAccount actor, Integer hotelId) {
        return reception.rooms(resolveHotel(actor, hotelId));
    }

    public List<ExtraServiceOption> extraServices(UserAccount actor, Integer hotelId) {
        return reception.extraServices(resolveHotel(actor, hotelId));
    }

    /**
     * Resepsiyon rezervasyon arama (kod / durum / giriş tarihi aralığı), sayfalı.
     * Otel kapsamı diğer resepsiyon uçlarıyla aynı (resolveHotel); boyut üst sınırı 50.
     */
    public PageResponse<ReservationSummary> searchReservations(UserAccount actor, Integer hotelId, String code,
                                                               ReservationStatus status, LocalDate from, LocalDate to,
                                                               int page, int size) {
        if (page < 0 || size < 1 || size > ReservationService.MAX_PAGE_SIZE) {
            throw DomainException.badRequest("VALIDATION_ERROR",
                    "Sayfa 0 veya büyük, boyut 1.." + ReservationService.MAX_PAGE_SIZE + " olmalıdır.");
        }
        if (from != null && to != null && to.isBefore(from)) {
            throw DomainException.badRequest("INVALID_DATE_RANGE", "Bitiş tarihi başlangıçtan önce olamaz.");
        }
        HotelSearch q = new HotelSearch(resolveHotel(actor, hotelId), code, status, from, to);
        return new PageResponse<>(reservationQueries.hotelReservations(q, page, size), page, size,
                reservationQueries.countHotelReservations(q));
    }

    /** Check-in: önce rezervasyon görünür mü (404), sonra procedure; yanıt yeni konaklama kaydı. */
    public StayResponse checkIn(UserAccount actor, int reservationId) {
        reservations.requireAccessible(actor, reservationId);
        int stayId = reception.checkIn(actor.id(), reservationId);
        return reception.stay(stayId).orElseThrow(() -> DomainException.notFound("Konaklama bulunamadı."));
    }

    /**
     * Rezervasyonun konaklama kaydı (14. gün; resepsiyon ekranı için). Ekran rezervasyon
     * listesinden gelir ama hesap ve check-out uç noktaları konaklama numarası (stayId) ister.
     * Önce rezervasyon personelin otelinde mi (değilse 404), sonra stays satırı (yoksa, yani
     * check-in yapılmamışsa 404). UQ_stays_reservation: bir rezervasyonun en fazla bir konaklaması var.
     */
    public StayResponse stayForReservation(UserAccount actor, int reservationId) {
        reservations.requireAccessible(actor, reservationId);
        return reception.stayByReservation(reservationId)
                .orElseThrow(() -> DomainException.notFound("Bu rezervasyon için check-in yapılmamış."));
    }

    /** Gelmedi: rezervasyon NO_SHOW olur; yanıt güncel rezervasyon ayrıntısı. */
    public ReservationResponse noShow(UserAccount actor, int reservationId, String reason) {
        reservations.requireAccessible(actor, reservationId);
        reception.noShow(actor.id(), reservationId, reason.strip());
        return reservations.get(actor, reservationId);
    }

    public StayServiceResponse addService(UserAccount actor, int stayId, int extraServiceId, int quantity) {
        requireStay(actor, stayId);
        int id = reception.addService(actor.id(), stayId, extraServiceId, quantity);
        return reception.stayService(id).orElseThrow(() -> DomainException.notFound("Hizmet kaydı bulunamadı."));
    }

    public StayServiceResponse voidService(UserAccount actor, int stayServiceId, String reason) {
        int hotelId = reception.stayServiceHotel(stayServiceId)
                .orElseThrow(() -> DomainException.notFound("Hizmet kaydı bulunamadı."));
        if (!canUseHotel(actor, hotelId)) {
            throw DomainException.notFound("Hizmet kaydı bulunamadı.");
        }
        reception.voidService(actor.id(), stayServiceId, reason.strip());
        return reception.stayService(stayServiceId).orElseThrow(() -> DomainException.notFound("Hizmet kaydı bulunamadı."));
    }

    public BillResponse bill(UserAccount actor, int stayId) {
        requireStay(actor, stayId);
        return reception.bill(actor.id(), stayId).orElseThrow(() -> DomainException.notFound("Konaklama bulunamadı."));
    }

    /**
     * Check-out. Procedure tek transaction'da: geç çıkış ücreti, bakiye tahsilatı, çıkış saati,
     * COMPLETED, boşalan gece kilitleri. Ardından trigger odayı CLEANING yapar ve temizlik işi açar.
     * Bu yüzden yanıttaki roomStatus sabit CLEANING'dir (sözleşme 9.3).
     * Tekrar istek: konaklama zaten kapalı olduğu için procedure 51003 -> 409 INVALID_STATUS döner;
     * ikinci tahsilat oluşmaz.
     */
    public CheckoutResult checkOut(UserAccount actor, int stayId, CheckoutRequest req) {
        requireStay(actor, stayId);
        log.info("Check-out isteği konaklama={} kullanıcı={} anahtar={}", stayId, actor.id(), req.idempotencyKey());
        reception.checkOut(actor.id(), stayId, req.lateCheckout(), partsJson.toJson(req.parts()));
        StayResponse stay = reception.stay(stayId).orElseThrow(() -> DomainException.notFound("Konaklama bulunamadı."));
        BillResponse bill = reception.bill(actor.id(), stayId).orElseThrow(() -> DomainException.notFound("Konaklama bulunamadı."));
        return new CheckoutResult(stayId, stay.reservationId(), ReservationStatus.COMPLETED, RoomStatus.CLEANING,
                stay.actualCheckOutAt(), bill, true);
    }

    // ---------------------------------------------------------------- yetki yardımcıları

    /**
     * Hangi otelin verisi? Kurallar sınıf açıklamasında. Paket içi + static: testte doğrudan denenir.
     * GUEST buraya hiç gelmez (SecurityConfig /reception/** RECEPTION/ADMIN), yine de 403 verilir.
     */
    static int resolveHotel(UserAccount actor, Integer requestedHotelId) {
        if (actor.role() == Role.RECEPTION) {
            if (actor.hotelId() == null) {
                throw forbidden("Resepsiyon hesabı bir otele bağlı değil.");
            }
            if (requestedHotelId != null && !requestedHotelId.equals(actor.hotelId())) {
                throw forbidden("Yalnızca kendi otelinizin verisini görebilirsiniz.");
            }
            return actor.hotelId();
        }
        if (actor.role() == Role.ADMIN) {
            if (requestedHotelId == null) {
                throw DomainException.badRequest("VALIDATION_ERROR", "Yönetici için hotelId parametresi zorunludur.");
            }
            return requestedHotelId;
        }
        throw forbidden("Bu işlem için yetkiniz yok.");
    }

    static boolean canUseHotel(UserAccount actor, int hotelId) {
        return actor.role() == Role.ADMIN
                || (actor.role() == Role.RECEPTION && actor.hotelId() != null && actor.hotelId() == hotelId);
    }

    private StayResponse requireStay(UserAccount actor, int stayId) {
        StayResponse stay = reception.stay(stayId).orElseThrow(() -> DomainException.notFound("Konaklama bulunamadı."));
        if (!canUseHotel(actor, stay.hotelId())) {
            throw DomainException.notFound("Konaklama bulunamadı.");
        }
        return stay;
    }

    private static DomainException forbidden(String message) {
        return new DomainException(HttpStatus.FORBIDDEN, "FORBIDDEN", message);
    }
}
