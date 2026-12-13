package com.anadoluhotels.repository;

import java.util.List;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

/**
 * Rezervasyonda konaklayan kişilerin (reservation_guests ara tablosu) okunması ve değiştirilmesi.
 *
 * NE YAPAR:
 *   - lockReservation : rezervasyonun durumunu ve kişi sayısını UPDLOCK ile okur. Transaction
 *                       bitene kadar başka işlem (ör. aynı anda iptal) bu satırı değiştiremez.
 *   - findGuestId     : belge (tip + ülke + numara) ile mevcut misafir; UQ_guests_document indeksiyle.
 *   - replace         : eski listeyi siler, yenisini position 1..n ile yazar.
 *
 * NEDEN çoktan çoğa ara tablo? Bir rezervasyonda birden çok kişi kalır, bir kişi de farklı
 * zamanlarda birçok rezervasyonda bulunabilir (3NF: misafir bilgisi tekrar yazılmaz).
 * Transaction sınırı OccupantService.replace'teki @Transactional'dır; bu sınıftaki tüm sorgular
 * aynı bağlantıda çalışır (Spring JdbcTemplate transaction'a bağlı bağlantıyı kullanır).
 * BAĞLANTILAR: OccupantService, V002 reservation_guests, V001 guests.
 */
@Repository
public class OccupantRepository {

    /** Kilitli okunan rezervasyon bilgisi. */
    public record LockedReservation(String status, int partySize) {
    }

    private final JdbcTemplate jdbc;

    public OccupantRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public Optional<LockedReservation> lockReservation(int reservationId) {
        return jdbc.query("SELECT status, party_size FROM dbo.reservations WITH (UPDLOCK, ROWLOCK) WHERE id = ?",
                (rs, i) -> new LockedReservation(rs.getString("status"), rs.getInt("party_size")), reservationId)
                .stream().findFirst();
    }

    public Optional<Integer> findGuestId(String documentType, String documentCountry, String documentNumber) {
        return jdbc.query("""
                SELECT id FROM dbo.guests
                WHERE document_type = ? AND document_country = ? AND document_number = ?
                """, (rs, i) -> rs.getInt("id"), documentType, documentCountry, documentNumber).stream().findFirst();
    }

    /** Tam liste değişimi: DELETE + sıralı INSERT (aynı transaction içinde, yarım kalmaz). */
    public void replace(int reservationId, List<Integer> guestIds) {
        jdbc.update("DELETE FROM dbo.reservation_guests WHERE reservation_id = ?", reservationId);
        for (int i = 0; i < guestIds.size(); i++) {
            jdbc.update("INSERT INTO dbo.reservation_guests (reservation_id, guest_id, position) VALUES (?, ?, ?)",
                    reservationId, guestIds.get(i), i + 1);
        }
    }
}
