package com.anadoluhotels.service;

import java.time.Clock;
import java.time.Instant;
import java.util.List;

import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.common.PageResponse;
import com.anadoluhotels.dto.ReservationDtos.CreateReservationRequest;
import com.anadoluhotels.dto.ReservationDtos.PaymentMethodResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.dto.ReservationDtos.ReservationSummary;
import com.anadoluhotels.repository.ReservationQueryRepository;
import com.anadoluhotels.repository.ReservationQueryRepository.ReservationAccess;
import com.anadoluhotels.repository.ReservationQueryRepository.Scope;
import com.anadoluhotels.security.UserAccount;

/**
 * Rezervasyon oluşturma ve görüntüleme iş akışı.
 *
 * NE YAPAR:
 *   - create  : rezervasyonu kimin adına açacağını belirler, procedure'ü çağırır, ayrıntıyı döner.
 *   - get     : "bu rezervasyonu görebilir mi?" kontrolü + ayrıntı (misafirde oda no gizli).
 *   - mine    : misafirin kendi rezervasyonları, sayfalı ve aktif/geçmiş filtreli.
 *   - paymentMethods : ödeme ekranı seçenekleri.
 *   - requireAccessible : ödeme/iptal servisi (PaymentService) de aynı kontrolü kullanır.
 *
 * YETKİ NEDEN İKİ YERDE?
 *   Yazma işlemlerinde asıl karar veritabanında: procedure'ler fn_actor_can_act ile kontrol eder
 *   ve 51007 (403) fırlatır. OKUMA ise düz SELECT olduğu için kontrolü burada, aynı kuralla yapıyoruz:
 *     GUEST     -> yalnızca kendi açtığı rezervasyon (users.guest_id = booker_guest_id)
 *     RECEPTION -> yalnızca kendi otelinin rezervasyonu (staff.hotel_id = oda tipinin oteli)
 *     ADMIN     -> hepsi
 *   Yetkisiz kişiye 403 değil 404 dönülür: "böyle bir rezervasyon var ama senin değil" bilgisi
 *   bile sızmasın (id'ler sıralı olduğu için tahmin edilebilir; IDOR saldırısı önlemi).
 *
 * BAĞLANTILAR: ReservationController, PaymentService (requireAccessible), ReservationQueryRepository,
 * V005 fn_actor_can_act / usp_create_reservation_hold, ReservationServiceTest.
 */
@Service
public class ReservationService {

    /** Sayfa boyutu üst sınırı: tek istekte çok büyük liste çekilip sunucu yorulmasın. */
    static final int MAX_PAGE_SIZE = 50;

    private final ReservationQueryRepository reservations;
    private final Clock clock;

    public ReservationService(ReservationQueryRepository reservations, Clock clock) {
        this.reservations = reservations;
        this.clock = clock;
    }

    public ReservationResponse create(UserAccount actor, CreateReservationRequest req) {
        int bookerGuestId = resolveBooker(actor, req);
        // Tarih sırası Java'da da kontrol edilir: kullanıcıya hızlı ve açık mesaj; procedure da aynı
        // kuralı (51010) ve CHECK kısıtı (CK_reservations_dates) ayrıca uygular.
        if (!req.checkOutDate().isAfter(req.checkInDate())) {
            throw DomainException.badRequest("INVALID_DATE_RANGE", "Çıkış tarihi giriş tarihinden sonra olmalıdır.");
        }
        ReservationQueryRepository.HoldResult hold = reservations.createHold(actor.id(), bookerGuestId,
                req.roomTypeId(), req.checkInDate(), req.checkOutDate(), req.partySize());
        // Az önce yazılan satırı aynı ayrıntı sorgusuyla geri okuyoruz: POST ve GET yanıtı birebir aynı
        // biçimde olsun (geceler, sürüm, oluşturma zamanı dahil).
        return view(actor, reservations.findDetail(hold.reservationId())
                .orElseThrow(() -> DomainException.notFound("Rezervasyon bulunamadı.")));
    }

    public ReservationResponse get(UserAccount actor, int reservationId) {
        requireAccessible(actor, reservationId);
        return view(actor, reservations.findDetail(reservationId)
                .orElseThrow(() -> DomainException.notFound("Rezervasyon bulunamadı.")));
    }

    public PageResponse<ReservationSummary> mine(UserAccount actor, Scope scope, int page, int size) {
        if (actor.role() != Role.GUEST || actor.guestId() == null) {
            // SecurityConfig/@PreAuthorize zaten engeller; bu satır ikinci emniyet kemeri.
            throw new DomainException(org.springframework.http.HttpStatus.FORBIDDEN, "FORBIDDEN",
                    "Bu liste yalnızca misafir hesapları içindir.");
        }
        if (page < 0 || size < 1 || size > MAX_PAGE_SIZE) {
            throw DomainException.badRequest("VALIDATION_ERROR",
                    "Sayfa 0 veya büyük, boyut 1.." + MAX_PAGE_SIZE + " olmalıdır.");
        }
        List<ReservationSummary> items = reservations.guestReservations(actor.guestId(), scope, page, size);
        long total = reservations.countGuestReservations(actor.guestId(), scope);
        return new PageResponse<>(items, page, size, total);
    }

    public List<PaymentMethodResponse> paymentMethods() {
        return reservations.activePaymentMethods();
    }

    /**
     * Rezervasyon var mı ve bu kullanıcı ona dokunabilir mi? İkisinin de cevabı "hayır" ise AYNI
     * hata (404) döner. Dönüş değeri ödeme/iptal servisinde otel bilgisi için kullanılır.
     */
    public ReservationAccess requireAccessible(UserAccount actor, int reservationId) {
        ReservationAccess access = reservations.findAccess(reservationId)
                .orElseThrow(() -> DomainException.notFound("Rezervasyon bulunamadı."));
        if (!canAccess(actor, access)) {
            throw DomainException.notFound("Rezervasyon bulunamadı.");
        }
        return access;
    }

    /** fn_actor_can_act (V005) kuralının Java karşılığı; iki liste birlikte değişmelidir. */
    static boolean canAccess(UserAccount actor, ReservationAccess access) {
        return switch (actor.role()) {
            case GUEST -> actor.guestId() != null && actor.guestId() == access.bookerGuestId();
            case RECEPTION -> actor.hotelId() != null && actor.hotelId() == access.hotelId();
            case ADMIN -> true;
        };
    }

    /**
     * Rezervasyonu kimin adına açıyoruz?
     *   GUEST     : her zaman kendisi; gövdedeki bookerGuestId yok sayılır (başkası adına açamaz).
     *   personel  : bookerGuestId zorunlu (resepsiyonda telefonla gelen misafir).
     */
    private static int resolveBooker(UserAccount actor, CreateReservationRequest req) {
        if (actor.role() == Role.GUEST) {
            if (actor.guestId() == null) {
                throw DomainException.badRequest("VALIDATION_ERROR", "Misafir hesabı bir misafir kaydına bağlı değil.");
            }
            return actor.guestId();
        }
        if (req.bookerGuestId() == null) {
            throw DomainException.badRequest("VALIDATION_ERROR", "Personel rezervasyonunda bookerGuestId zorunludur.");
        }
        return req.bookerGuestId();
    }

    /** Sunucu saatini ekler; misafir görünümünde oda numarasını kaldırır. */
    private ReservationResponse view(UserAccount actor, ReservationResponse r) {
        Instant now = clock.instant();
        ReservationResponse withTime = new ReservationResponse(r.id(), r.reservationCode(), r.hotelId(), r.hotelName(),
                r.roomTypeName(), r.checkInDate(), r.checkOutDate(), r.partySize(), r.status(), r.roomAmount(),
                r.holdExpiresAt(), now, r.confirmedAt(), r.createdAt(), r.nights(), r.occupants(), r.version(),
                r.roomNumber());
        return actor.role() == Role.GUEST ? withTime.withoutRoomNumber() : withTime;
    }
}
