package com.anadoluhotels.service;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.OccupantDtos.GuestRequest;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.repository.OccupantRepository;
import com.anadoluhotels.repository.OccupantRepository.LockedReservation;
import com.anadoluhotels.repository.UserAccountRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * Konaklayan kişi listesini değiştirir (PUT /reservations/{id}/occupants).
 *
 * ADIMLAR (tek @Transactional: biri hata verirse hepsi geri alınır):
 *   1) Erişim: rezervasyon sahibi veya o otelin personeli değilse 404 (ReservationService).
 *   2) Rezervasyon UPDLOCK ile okunur; yalnızca PENDING/CONFIRMED/CHECKED_IN'de değiştirilebilir
 *      (bitmiş/iptal rezervasyonun kişi listesi tarihî kayıttır) -> değilse 409 INVALID_STATUS.
 *   3) Kişi sayısı party_size'ı aşamaz -> 400 CAPACITY_EXCEEDED (SQL 51005 ile aynı kod).
 *   4) Aynı belge listede iki kez olamaz -> 400 VALIDATION_ERROR.
 *   5) Her kişi belgeyle aranır; yoksa guests'e eklenir (UserAccountRepository.insertGuest, kayıt
 *      akışıyla aynı INSERT). Varsa mevcut kayıt kullanılır, bilgileri DEĞİŞTİRİLMEZ (başkasının
 *      misafir kaydını rezervasyon formundan düzenlemek mümkün olmasın).
 *   6) Ara tablo silinip yeniden yazılır; güncel ayrıntı döner.
 *
 * NEDEN procedure değil? Kural basit ve tek tabloya yazıyor; transaction Spring'de yönetiliyor.
 * Kritik ve çok tablolu işlemler (ödeme, check-in/out) procedure'de kalır.
 * BAĞLANTILAR: OccupantController, OccupantRepository, UserAccountRepository, ReservationService,
 * OccupantServiceTest.
 */
@Service
public class OccupantService {

    private final ReservationService reservations;
    private final OccupantRepository occupants;
    private final UserAccountRepository guests;

    public OccupantService(ReservationService reservations, OccupantRepository occupants, UserAccountRepository guests) {
        this.reservations = reservations;
        this.occupants = occupants;
        this.guests = guests;
    }

    @Transactional
    public ReservationResponse replace(UserAccount actor, int reservationId, List<GuestRequest> people) {
        reservations.requireAccessible(actor, reservationId);
        LockedReservation r = occupants.lockReservation(reservationId)
                .orElseThrow(() -> DomainException.notFound("Rezervasyon bulunamadı."));
        if (!Set.of("PENDING", "CONFIRMED", "CHECKED_IN").contains(r.status())) {
            throw DomainException.conflict("INVALID_STATUS", "Bu rezervasyonun kişi listesi artık değiştirilemez.");
        }
        if (people.size() > r.partySize()) {
            throw DomainException.badRequest("CAPACITY_EXCEEDED",
                    "Kişi sayısı rezervasyondaki " + r.partySize() + " kişiyi aşamaz.");
        }
        // 1. tur: yalnızca kontrol (yinelenen belge). Hiçbir yazma yapılmadan önce bütün liste doğrulanır;
        // aksi hâlde ilk kişiler guests'e eklenip sonra hata verilirdi (transaction geri alsa da gereksiz iş).
        Set<String> seen = new HashSet<>();
        for (GuestRequest g : people) {
            if (!seen.add(key(g))) {
                throw DomainException.badRequest("VALIDATION_ERROR",
                        "Aynı kimlik belgesi listede iki kez var: " + g.documentNumber().strip());
            }
        }
        // 2. tur: kişileri bul ya da ekle.
        List<Integer> guestIds = new ArrayList<>();
        for (GuestRequest g : people) {
            // Ülke kodu büyük harfe çevrilir: CK_guests_document_country (V001) büyük harf ister.
            String country = g.documentCountry().toUpperCase(Locale.ROOT);
            String number = g.documentNumber().strip();
            guestIds.add(occupants.findGuestId(g.documentType().name(), country, number)
                    .orElseGet(() -> guests.insertGuest(g.firstName().strip(), g.lastName().strip(),
                            g.documentType().name(), country, number, g.birthDate(), blankToNull(g.phone()),
                            blankToNull(g.email()))));
        }
        occupants.replace(reservationId, guestIds);
        return reservations.get(actor, reservationId);
    }

    /** Belge anahtarı: tip | ÜLKE | numara (UQ_guests_document ile aynı üçlü). */
    private static String key(GuestRequest g) {
        return g.documentType() + "|" + g.documentCountry().toUpperCase(Locale.ROOT) + "|" + g.documentNumber().strip();
    }

    private static String blankToNull(String s) {
        return s == null || s.isBlank() ? null : s.strip();
    }
}
