package com.anadoluhotels.mail;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.text.DecimalFormat;
import java.text.DecimalFormatSymbols;
import java.time.format.DateTimeFormatter;
import java.time.temporal.ChronoUnit;
import java.util.Locale;

import com.anadoluhotels.repository.EmailOutboxRepository.PendingEmail;

/**
 * Rezervasyon onay e-postasının konu ve metnini üretir (saf fonksiyon, Spring bean'i değil).
 *
 * NEDEN ayrı sınıf? Metin üretimi gönderimden ayrılınca veritabanı ve SMTP olmadan birim testle
 * doğrulanabilir (ReservationConfirmationMailTest). Gönderen EmailOutboxJob yalnızca bunu çağırır.
 * NEDEN düz metin (HTML değil)? Her e-posta istemcisinde aynı görünür, spam filtresine daha az
 * takılır ve şablon motoru (Thymeleaf vb.) bağımlılığı gerekmez.
 *
 * İÇERİK: rezervasyon kodu, otel, oda tipi, giriş/çıkış tarihi (giriş 14.00, çıkış 12.00 kuralı;
 * docs/project-contract.md), gece ve kişi sayısı, oda bedeli ve iptal kuralı (girişe 24 saatten
 * fazla varsa %50 iade; V006 usp_cancel_reservation). Kart bilgisi vb. hassas veri YAZILMAZ.
 *
 * BAĞLANTILAR: EmailOutboxRepository.PendingEmail (veri), EmailOutboxJob (gönderen).
 */
public final class ReservationConfirmationMail {

    /** Türkçe gün.ay.yıl (ör. 20.12.2026); ekrandaki formatDate ile aynı biçim (frontend format.ts). */
    private static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("dd.MM.yyyy");

    private ReservationConfirmationMail() {
    }

    /** Konu satırı: misafir gelen kutusunda kodu doğrudan görsün. */
    public static String subject(PendingEmail mail) {
        return "Rezervasyonunuz onaylandı - " + mail.reservationCode();
    }

    /** E-posta gövdesi (düz metin). */
    public static String body(PendingEmail mail) {
        long nights = ChronoUnit.DAYS.between(mail.checkInDate(), mail.checkOutDate());
        return """
                Sayın %s,

                %s rezervasyonunuz ödemenizle birlikte onaylandı.

                Rezervasyon kodu : %s
                Otel             : %s
                Oda tipi         : %s
                Giriş            : %s, saat 14.00'ten itibaren
                Çıkış            : %s, saat 12.00'ye kadar
                Konaklama        : %d gece, %d kişi
                Oda bedeli       : %s TL

                İptal kuralı: Giriş saatine 24 saatten fazla varken iptal ederseniz oda bedelinin
                %%50'si iade edilir; daha geç iptallerde iade yapılmaz.

                Rezervasyonunuzu "Rezervasyonlarım" sayfasından görüntüleyebilirsiniz.

                Anadolu Hotels
                (Bu e-posta otomatik gönderilmiştir, lütfen yanıtlamayın.)
                """.formatted(
                mail.guestName(), mail.hotelName(), mail.reservationCode(), mail.hotelName(),
                mail.roomTypeName(), DATE.format(mail.checkInDate()), DATE.format(mail.checkOutDate()),
                nights, mail.partySize(), money(mail.totalRoomAmount()));
    }

    /**
     * 12500.5 -> "12.500,50": Türkçe binlik nokta, ondalık virgül.
     * NEDEN BigDecimal + DecimalFormat? Para hiçbir yerde double'a çevrilmez (yuvarlama hatası olmasın);
     * DecimalFormat BigDecimal'i doğrudan biçimler. Locale açıkça "tr-TR" verilir ki sunucunun dil
     * ayarı (Mac'te İngilizce olabilir) sonucu değiştirmesin.
     */
    static String money(BigDecimal amount) {
        DecimalFormat format = new DecimalFormat("#,##0.00", DecimalFormatSymbols.getInstance(Locale.forLanguageTag("tr-TR")));
        return format.format(amount.setScale(2, RoundingMode.HALF_UP));
    }
}
