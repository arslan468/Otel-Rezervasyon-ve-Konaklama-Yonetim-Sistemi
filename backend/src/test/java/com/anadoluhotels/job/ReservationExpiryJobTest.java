package com.anadoluhotels.job;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.util.List;

import org.junit.jupiter.api.Test;

import com.anadoluhotels.repository.ProcedureExecutor;

/**
 * ReservationExpiryJob birim testi.
 *
 * NE TEST EDER:
 *   - İş, usp_expire_reservations'ı actor NULL ve kaynak "JOB" ile çağırır (audit'te sistem işi görünür).
 *   - Veritabanı hatası zamanlayıcıya fırlatılmaz (bir sonraki dakika yeniden denenir).
 * BAĞLANTILAR: ReservationExpiryJob, ProcedureExecutor, V006 usp_expire_reservations.
 */
class ReservationExpiryJobTest {

    private final ProcedureExecutor procedures = mock(ProcedureExecutor.class);
    private final ReservationExpiryJob job = new ReservationExpiryJob(procedures);

    @Test
    void callsProcedureAsJobWithoutActor() {
        when(procedures.queryProcedure(isNull(), eq(ProcedureExecutor.SOURCE_JOB), eq("dbo.usp_expire_reservations"),
                any(), any())).thenReturn(List.of(3));
        assertThat(job.runOnce()).isEqualTo(3);
    }

    @Test
    void failureIsSwallowedAndLogged() {
        when(procedures.queryProcedure(isNull(), eq(ProcedureExecutor.SOURCE_JOB), eq("dbo.usp_expire_reservations"),
                any(), any())).thenThrow(new IllegalStateException("bağlantı yok"));
        job.expireUnpaidHolds();   // istisna dışarı çıkmamalı
    }
}
