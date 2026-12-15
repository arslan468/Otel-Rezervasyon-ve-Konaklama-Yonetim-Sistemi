package com.anadoluhotels.repository;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

/**
 * E-posta kuyruğu (dbo.email_outbox) için veri erişimi.
 *
 * NE YAPAR: Gönderilecek onay e-postalarını kuyruktan "sahiplenir" (claim), gönderim sonucunu yazar.
 * Kuyruğa YAZAN taraf burası değildir: V006 usp_pay_reservation ödemeyle AYNI transaction içinde
 * PENDING satırı ekler (outbox deseni). Bu sınıf yalnız okuyup durumu ilerletir:
 *
 *   PENDING ──claim──> PROCESSING ──başarılı──> SENT
 *                          │
 *                          └──hata──> PENDING (attempts+1, next_attempt_at ileri) ... 3. hatada FAILED
 *
 * NEDEN JdbcTemplate (JPA değil)? Sahiplenme tek bir atomik "UPDATE ... OUTPUT" cümlesidir; JPA ile
 * önce SELECT sonra UPDATE yapmak iki backend kopyası aynı satırı alabilsin diye yarış açardı.
 * Zamanlar SQL Server'ın SYSUTCDATETIME()'ından alınır: kuyruğu yazan prosedür de aynı saati kullanır,
 * Java ile veritabanı saati arasındaki küçük fark "henüz zamanı gelmedi" hatasına yol açmaz.
 *
 * BAĞLANTILAR: V002 email_outbox tablosu (CHECK: attempts <= 3, status listesi), V006
 * usp_pay_reservation (kuyruğa yazar), V010 IX_outbox_pending indeksi (claim sorgusunun WHERE'i),
 * mail/EmailOutboxJob (çağıran), EmailOutboxRepositoryTest.
 */
@Repository
public class EmailOutboxRepository {

    /** V002'deki CHECK (attempts <= 3) ile aynı sınır: 3. başarısız denemeden sonra satır FAILED olur. */
    public static final int MAX_ATTEMPTS = 3;

    /**
     * PROCESSING'de bu kadar dakikadan uzun kalan satır "takılmış" sayılır ve yeniden alınır.
     * NEDEN? Gönderim sırasında backend kapanırsa satır PROCESSING'de kalır; bu kural olmasa o
     * e-posta hiç gitmezdi. 10 dk, SMTP zaman aşımlarının (application.yml: 5 sn) çok üstündedir;
     * yani hâlâ gönderilmekte olan bir satır yanlışlıkla ikinci kez alınmaz.
     */
    static final int STALE_PROCESSING_MINUTES = 10;

    private final JdbcTemplate jdbc;

    public EmailOutboxRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** Sahiplenilen kuyruk satırı + e-posta metni için gereken rezervasyon bilgileri. */
    public record PendingEmail(
            long id,
            int reservationId,
            String recipientEmail,
            int attempts,             // Bu denemeden ÖNCEKİ başarısız deneme sayısı (0, 1 veya 2).
            String reservationCode,   // AHyyMMdd-00001 biçimi (V005).
            String guestName,
            String hotelName,
            String roomTypeName,
            LocalDate checkInDate,
            LocalDate checkOutDate,
            int partySize,
            BigDecimal totalRoomAmount) {
    }

    /**
     * Zamanı gelmiş en fazla {@code limit} satırı tek atomik cümleyle PROCESSING yapar ve döner.
     *
     * NASIL ÇALIŞIR (savunmada sorulabilir):
     *   - UPDATE TOP(n) ... OUTPUT inserted.*: seçme ve işaretleme AYNI cümlede; iki iş aynı anda
     *     çalışsa bile bir satırı yalnız biri alır.
     *   - WITH (READPAST, UPDLOCK, ROWLOCK): başka işin kilitlediği satırı beklemeden atlar
     *     (kuyruk tablolarında bilinen desen); ikinci kopya bloklanmaz, sıradaki satırlara geçer.
     *   - WHERE status='PENDING' AND next_attempt_at <= şimdi: IX_outbox_pending (status,
     *     next_attempt_at) indeksiyle doğrudan aranır; tüm tablo taranmaz.
     *   - Takılmış PROCESSING satırları (claimed_at 10 dk'dan eski) da yeniden alınır.
     * Ardından rezervasyon/otel bilgileri ayrı bir okuma sorgusuyla eklenir.
     */
    public List<PendingEmail> claimDue(int limit) {
        List<Long> ids = jdbc.queryForList("""
                UPDATE TOP (?) o
                SET status = 'PROCESSING', claimed_at = SYSUTCDATETIME()
                OUTPUT inserted.id
                FROM dbo.email_outbox AS o WITH (READPAST, UPDLOCK, ROWLOCK)
                WHERE (o.status = 'PENDING' AND o.next_attempt_at <= SYSUTCDATETIME())
                   OR (o.status = 'PROCESSING'
                       AND o.claimed_at < DATEADD(minute, -?, SYSUTCDATETIME()))
                """, Long.class, limit, STALE_PROCESSING_MINUTES);
        if (ids.isEmpty()) {
            return List.of();
        }
        // IN listesi için "?, ?, ?" yer tutucuları; değerler yine parametre olarak gider (SQL injection yok).
        String placeholders = String.join(", ", ids.stream().map(id -> "?").toList());
        return jdbc.query("""
                SELECT o.id, o.reservation_id, o.recipient_email, o.attempts,
                       r.reservation_code, r.check_in_date, r.check_out_date, r.party_size,
                       CONCAT(g.first_name, N' ', g.last_name) AS guest_name,
                       h.name AS hotel_name, rt.name AS room_type_name,
                       (SELECT ISNULL(SUM(rn.unit_price), 0) FROM dbo.reservation_nights AS rn
                        WHERE rn.reservation_id = r.id) AS total_room_amount
                FROM dbo.email_outbox AS o
                JOIN dbo.reservations AS r  ON r.id = o.reservation_id
                JOIN dbo.guests       AS g  ON g.id = r.booker_guest_id
                JOIN dbo.rooms        AS rm ON rm.id = r.room_id
                JOIN dbo.room_types   AS rt ON rt.id = rm.room_type_id
                JOIN dbo.hotels       AS h  ON h.id = rt.hotel_id
                WHERE o.id IN (%s)
                ORDER BY o.id
                """.formatted(placeholders),
                (rs, i) -> new PendingEmail(
                        rs.getLong("id"), rs.getInt("reservation_id"), rs.getString("recipient_email"),
                        rs.getInt("attempts"), rs.getString("reservation_code"), rs.getString("guest_name"),
                        rs.getString("hotel_name"), rs.getString("room_type_name"),
                        rs.getObject("check_in_date", LocalDate.class), rs.getObject("check_out_date", LocalDate.class),
                        rs.getInt("party_size"), rs.getBigDecimal("total_room_amount")),
                ids.toArray());
    }

    /** Gönderim başarılı: SENT + sent_at (V002 CHECK: SENT ise sent_at dolu olmalı). */
    public void markSent(long id) {
        jdbc.update("""
                UPDATE dbo.email_outbox
                SET status = 'SENT', sent_at = SYSUTCDATETIME(), last_error = NULL
                WHERE id = ? AND status = 'PROCESSING'
                """, id);
    }

    /**
     * Gönderim başarısız: deneme sayısını artırır.
     *   - 3. hata (MAX_ATTEMPTS) -> FAILED: artık denenmez; yönetici last_error'a bakıp nedenini görür.
     *   - Daha azsa -> PENDING, bir sonraki deneme "deneme sayısı × 5 dakika" sonra (5, 10 dk).
     *     NEDEN beklemeli? SMTP geçici olarak çöktüyse hemen tekrar denemek yine başarısız olur.
     * Hata mesajı 500 karaktere kısaltılır (kolon nvarchar(500)); içinde şifre bulunmaz, çünkü
     * EmailOutboxJob yalnız istisna sınıfı + mesajı yazar, kimlik bilgisi yazmaz.
     */
    public void markFailed(long id, int previousAttempts, String error) {
        int attempts = previousAttempts + 1;
        String status = attempts >= MAX_ATTEMPTS ? "FAILED" : "PENDING";
        String shortError = error == null ? null : error.substring(0, Math.min(error.length(), 500));
        jdbc.update("""
                UPDATE dbo.email_outbox
                SET status = ?, attempts = ?, last_error = ?, claimed_at = NULL,
                    next_attempt_at = DATEADD(minute, ? * 5, SYSUTCDATETIME())
                WHERE id = ? AND status = 'PROCESSING'
                """, status, attempts, shortError, attempts, id);
    }
}
