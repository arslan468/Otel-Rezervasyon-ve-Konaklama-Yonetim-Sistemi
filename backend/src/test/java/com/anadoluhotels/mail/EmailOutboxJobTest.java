package com.anadoluhotels.mail;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.contains;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.mail.MailSendException;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;

import com.anadoluhotels.repository.EmailOutboxRepository;
import com.anadoluhotels.repository.EmailOutboxRepository.PendingEmail;

/**
 * EmailOutboxJob birim testi (veritabanı ve SMTP taklit edilir).
 *
 * NE TEST EDER:
 *   - Kuyruktan alınan e-posta doğru alıcıya, doğru konu ve gönderenle gider; satır SENT yapılır.
 *   - SMTP hatasında satır SENT yapılmaz, markFailed önceki deneme sayısıyla çağrılır (3 deneme kuralı).
 *   - Bir e-postanın hatası aynı turdaki diğerlerini durdurmaz.
 *   - Kuyruk okunurken veritabanı hatası zamanlayıcıya fırlatılmaz (bir sonraki dakika yeniden denenir).
 * Sorgunun kendisi gerçek SQL Server'da database/tests/13_email_outbox.sql ile test edilir.
 * BAĞLANTILAR: EmailOutboxJob, EmailOutboxRepository, ReservationConfirmationMail.
 */
class EmailOutboxJobTest {

    private final EmailOutboxRepository outbox = mock(EmailOutboxRepository.class);
    private final JavaMailSender mailSender = mock(JavaMailSender.class);
    private final EmailOutboxJob job = new EmailOutboxJob(outbox, mailSender, "otel@example.com");

    /** Testlerde kullanılan örnek kuyruk satırı; attempts = önceki başarısız deneme sayısı. */
    static PendingEmail sample(long id, String to, int attempts) {
        return new PendingEmail(id, 42, to, attempts, "AH261220-00042", "Ada Yılmaz", "Anadolu Kapadokya",
                "Deluxe Çift", LocalDate.of(2026, 12, 20), LocalDate.of(2026, 12, 23), 2, new BigDecimal("7500.00"));
    }

    @Test
    void sendsAndMarksSent() {
        when(outbox.claimDue(EmailOutboxJob.BATCH_SIZE)).thenReturn(List.of(sample(1, "ada@test.local", 0)));

        assertThat(job.runOnce()).isEqualTo(1);

        ArgumentCaptor<SimpleMailMessage> sent = ArgumentCaptor.forClass(SimpleMailMessage.class);
        verify(mailSender).send(sent.capture());
        assertThat(sent.getValue().getTo()).containsExactly("ada@test.local");
        assertThat(sent.getValue().getFrom()).isEqualTo("otel@example.com");
        assertThat(sent.getValue().getSubject()).contains("AH261220-00042");
        verify(outbox).markSent(1);
        verify(outbox, never()).markFailed(anyLong(), anyInt(), any());
    }

    @Test
    void smtpFailureIsRecordedAndOthersStillSent() {
        when(outbox.claimDue(EmailOutboxJob.BATCH_SIZE))
                .thenReturn(List.of(sample(1, "bozuk@test.local", 2), sample(2, "ada@test.local", 0)));
        // Yalnız ilk alıcıya gönderim başarısız olsun.
        doThrow(new MailSendException("SMTP yanıt vermedi"))
                .when(mailSender).send(org.mockito.ArgumentMatchers.<SimpleMailMessage>argThat(
                        m -> m != null && m.getTo() != null && "bozuk@test.local".equals(m.getTo()[0])));

        assertThat(job.runOnce()).isEqualTo(1);

        // Önceki 2 deneme + bu hata = 3 -> repository satırı FAILED yapar (sınır orada).
        verify(outbox).markFailed(eq(1L), eq(2), contains("SMTP yanıt vermedi"));
        verify(outbox, never()).markSent(1);
        verify(outbox).markSent(2);
    }

    @Test
    void databaseFailureIsSwallowed() {
        when(outbox.claimDue(anyInt())).thenThrow(new IllegalStateException("bağlantı yok"));
        job.sendPending();   // istisna dışarı çıkmamalı
        verify(mailSender, never()).send(any(SimpleMailMessage.class));
    }
}
