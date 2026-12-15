package com.anadoluhotels.mail;

import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import com.anadoluhotels.repository.EmailOutboxRepository;
import com.anadoluhotels.repository.EmailOutboxRepository.PendingEmail;

/**
 * Rezervasyon onay e-postalarını kuyruktan (email_outbox) alıp gönderen zamanlanmış iş.
 *
 * AKIŞ (outbox deseni, savunmada anlatılacak):
 *   1) Misafir öder -> V006 usp_pay_reservation TEK transaction'da: ödeme + CONFIRMED + kuyruğa
 *      PENDING e-posta satırı. SMTP'ye o an hiç dokunulmaz.
 *   2) Bu iş dakikada bir zamanı gelmiş satırları sahiplenir (EmailOutboxRepository.claimDue).
 *   3) Her satır için metni üretir (ReservationConfirmationMail) ve JavaMailSender ile gönderir.
 *   4) Başarılıysa SENT; hata olursa attempts+1 ve 5/10 dk sonra yeniden; 3. hatada FAILED.
 * NEDEN böyle? Gmail o an çalışmasa bile ödeme/onay geri alınmaz; e-posta sonra yine gider.
 * Tersine, transaction geri alınırsa (ör. tutar uyuşmazlığı 51004) kuyruk satırı da hiç oluşmaz,
 * yani "onaylanmamış rezervasyona onay e-postası" gidemez.
 *
 * NE ZAMAN ÇALIŞIR? İki koşul birlikte sağlanmalı:
 *   - app.mail-enabled=true (MAIL_ENABLED): yerelde ve CI'da varsayılan kapalı; gerçek e-posta gitmez.
 *   - app.jobs.enabled=true (JOBS_ENABLED): aynı veritabanına bağlı ikinci kopyada işler kapatılabilir.
 * Kapalıyken satırlar kuyrukta PENDING bekler; açılınca biriken e-postalar gönderilir.
 * Gmail bilgileri (MAIL_USERNAME / MAIL_PASSWORD uygulama şifresi) yalnız Mac'teki .env'dedir.
 *
 * BAĞLANTILAR: application.yml spring.mail + app.mail-enabled, SchedulingConfig (@EnableScheduling),
 * EmailOutboxRepository, ReservationConfirmationMail, V002/V006/V010, EmailOutboxJobTest.
 */
@Component
@ConditionalOnProperty(name = {"app.mail-enabled", "app.jobs.enabled"}, havingValue = "true")
public class EmailOutboxJob {

    private static final Logger log = LoggerFactory.getLogger(EmailOutboxJob.class);

    /** Bir turda en fazla bu kadar e-posta: Gmail gönderim sınırına takılmamak ve turu kısa tutmak için. */
    static final int BATCH_SIZE = 20;

    private final EmailOutboxRepository outbox;
    private final JavaMailSender mailSender;
    private final String from;

    /**
     * @param from Gönderen adresi; Gmail SMTP yalnız oturum açan hesabın adresinden göndermeye izin
     *             verir, bu yüzden spring.mail.username ile aynıdır.
     */
    public EmailOutboxJob(EmailOutboxRepository outbox, JavaMailSender mailSender,
                          @Value("${spring.mail.username}") String from) {
        this.outbox = outbox;
        this.mailSender = mailSender;
        this.from = from;
    }

    /** Dakikada bir; fixedDelay: önceki tur bitmeden yenisi başlamaz (ReservationExpiryJob ile aynı gerekçe). */
    @Scheduled(fixedDelay = 60_000, initialDelay = 45_000)
    public void sendPending() {
        try {
            int sent = runOnce();
            if (sent > 0) {
                log.info("{} onay e-postası gönderildi.", sent);
            }
        } catch (RuntimeException ex) {
            // Kuyruğu okurken veritabanı hatası: bir sonraki dakikada yeniden denenir, uygulama çökmez.
            log.warn("E-posta kuyruğu işlenemedi: {}", ex.getMessage());
        }
    }

    /** Tek tur; başarıyla gönderilen e-posta sayısını döner (test bunu doğrudan çağırır). */
    public int runOnce() {
        List<PendingEmail> batch = outbox.claimDue(BATCH_SIZE);
        int sent = 0;
        for (PendingEmail mail : batch) {
            // Her e-posta kendi try'ında: biri başarısız olsa da diğerleri gönderilir.
            try {
                SimpleMailMessage message = new SimpleMailMessage();
                message.setFrom(from);
                message.setTo(mail.recipientEmail());
                message.setSubject(ReservationConfirmationMail.subject(mail));
                message.setText(ReservationConfirmationMail.body(mail));
                mailSender.send(message);
                outbox.markSent(mail.id());
                sent++;
            } catch (RuntimeException ex) {
                // Log'a alıcı adresi yazılmaz (kişisel veri); kuyruk satır no'su yeterli.
                String error = ex.getClass().getSimpleName() + ": " + ex.getMessage();
                log.warn("Kuyruk #{} e-postası gönderilemedi (deneme {}): {}", mail.id(), mail.attempts() + 1, error);
                outbox.markFailed(mail.id(), mail.attempts(), error);
            }
        }
        return sent;
    }
}
