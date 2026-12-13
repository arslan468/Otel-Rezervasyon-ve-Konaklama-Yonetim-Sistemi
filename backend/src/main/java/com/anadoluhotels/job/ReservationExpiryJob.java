package com.anadoluhotels.job;

import java.util.LinkedHashMap;
import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import com.anadoluhotels.repository.ProcedureExecutor;

/**
 * Ödeme süresi dolan rezervasyonları kapatan zamanlanmış iş (dakikada bir).
 *
 * NE YAPAR: V006 dbo.usp_expire_reservations'ı çağırır. Procedure, hold_expires_at geçmiş PENDING
 * rezervasyonları tek UPDATE ile EXPIRED yapar; V003 trigger'ı o gecelerin oda kilitlerini
 * (room_night_locks) siler, böylece oda tekrar satılabilir olur. Kaç tane kapatıldığı loglanır.
 *
 * NEDEN gerekli? Müsaitlik araması süresi dolmuş blokajları zaten "boş" sayar (V005), ama kayıt
 * PENDING kalırsa "Rezervasyonlarım" ekranı yanlış durum gösterir ve kilit satırları birikir.
 * NEDEN fixedDelay? Bir çalışma bitmeden diğeri başlamaz (fixedRate'te uzun süren çalışma üst üste
 * binebilirdi). Hata olursa loglanır, iş bir sonraki dakikada yeniden dener; uygulama çökmez.
 * NEDEN actor NULL, source JOB? İşi bir kullanıcı değil sistem yapıyor; audit_logs'ta "JOB" görünür.
 * app.jobs.enabled=false ile kapatılabilir (ör. aynı veritabanına bağlı ikinci bir backend kopyası
 * varsa iş tek yerde çalışsın). Zamanlamayı açan @EnableScheduling: SchedulingConfig.
 *
 * BAĞLANTILAR: V006 usp_expire_reservations, V003 tr_reservations_inventory, ProcedureExecutor,
 * SchedulingConfig, ReservationExpiryJobTest.
 */
@Component
@ConditionalOnProperty(name = "app.jobs.enabled", havingValue = "true", matchIfMissing = true)
public class ReservationExpiryJob {

    private static final Logger log = LoggerFactory.getLogger(ReservationExpiryJob.class);

    private final ProcedureExecutor procedures;

    public ReservationExpiryJob(ProcedureExecutor procedures) {
        this.procedures = procedures;
    }

    /** initialDelay: uygulama açılır açılmaz değil, bağlantı havuzu hazır olunca (30 sn sonra) başlar. */
    @Scheduled(fixedDelay = 60_000, initialDelay = 30_000)
    public void expireUnpaidHolds() {
        try {
            int count = runOnce();
            if (count > 0) {
                log.info("Ödeme süresi dolan {} rezervasyon EXPIRED yapıldı.", count);
            }
        } catch (RuntimeException ex) {
            // Yakalanmazsa Spring yine bir sonraki çalışmayı yapar ama log gürültülü olur; tek satır uyarı yeter.
            log.warn("Süre dolumu işi çalışamadı: {}", ex.getMessage());
        }
    }

    /** Tek çalıştırma; kapatılan rezervasyon sayısını döner. Paket dışından (test) çağrılabilir. */
    public int runOnce() {
        List<Integer> rows = procedures.queryProcedure(null, ProcedureExecutor.SOURCE_JOB,
                "dbo.usp_expire_reservations", new LinkedHashMap<>(), (rs, i) -> rs.getInt("expired_count"));
        return rows.isEmpty() ? 0 : rows.get(0);
    }
}
