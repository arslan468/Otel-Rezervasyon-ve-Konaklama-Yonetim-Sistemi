package com.anadoluhotels.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Instant;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;

import com.anadoluhotels.common.DomainEnums.CleaningStatus;
import com.anadoluhotels.common.DomainEnums.Role;
import com.anadoluhotels.dto.CleaningDtos.CleaningTaskResponse;
import com.anadoluhotels.repository.CleaningRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * CleaningService birim testi.
 *
 * NE TEST EDER:
 *   - Başarılı başlatma güncel satırı döner.
 *   - 0 satır etkilenince sebep ayrılır: sürüm değiştiyse 409 VERSION_CONFLICT, sürüm aynı ama
 *     durum uymuyorsa 409 INVALID_STATUS.
 *   - Başka otelin işi 404 ve UPDATE hiç çalışmaz.
 *   - Boş not null'a çevrilir (mevcut not korunur).
 * BAĞLANTILAR: CleaningService, CleaningRepository, V008 tr_cleaning_tasks_room_status.
 */
class CleaningServiceTest {

    private final CleaningRepository repo = mock(CleaningRepository.class);
    private final CleaningService service = new CleaningService(repo);
    private final UserAccount staff = new UserAccount(7, "r@test.local", "h", Role.RECEPTION, true, null, 3, 1, "Resepsiyon");

    private CleaningTaskResponse task(int hotelId, CleaningStatus status, String version) {
        return new CleaningTaskResponse(33, hotelId, 5, "101", status == CleaningStatus.PENDING ? null : 12,
                status == CleaningStatus.PENDING ? null : "Kat Görevlisi", status, null,
                Instant.parse("2026-12-13T08:30:00Z"), null, null, version);
    }

    @Test
    void startReturnsUpdatedTask() {
        when(repo.find(33)).thenReturn(Optional.of(task(1, CleaningStatus.PENDING, "00000000000007D1")),
                Optional.of(task(1, CleaningStatus.IN_PROGRESS, "00000000000007D2")));
        when(repo.start(7, 33, 12, "00000000000007D1")).thenReturn(1);
        assertThat(service.start(staff, 33, 12, "00000000000007D1").status()).isEqualTo(CleaningStatus.IN_PROGRESS);
    }

    @Test
    void zeroRowsExplainsWhy() {
        // Başkası araya girmiş: sürüm farklı.
        when(repo.find(33)).thenReturn(Optional.of(task(1, CleaningStatus.IN_PROGRESS, "00000000000007D2")));
        when(repo.start(7, 33, 12, "00000000000007D1")).thenReturn(0);
        assertThatThrownBy(() -> service.start(staff, 33, 12, "00000000000007D1"))
                .extracting("code").isEqualTo("VERSION_CONFLICT");

        // Sürüm aynı ama iş zaten başlamış: durum hatası.
        when(repo.start(7, 33, 12, "00000000000007d2")).thenReturn(0);
        assertThatThrownBy(() -> service.start(staff, 33, 12, "00000000000007d2"))
                .extracting("code").isEqualTo("INVALID_STATUS");
    }

    @Test
    void foreignHotelTaskIsNotFound() {
        when(repo.find(33)).thenReturn(Optional.of(task(2, CleaningStatus.IN_PROGRESS, "00000000000007D1")));
        assertThatThrownBy(() -> service.complete(staff, 33, "00000000000007D1", null))
                .extracting("status").isEqualTo(HttpStatus.NOT_FOUND);
        verify(repo, never()).complete(anyInt(), anyInt(), anyString(), anyString());
    }

    @Test
    void blankNotesBecomeNull() {
        when(repo.find(33)).thenReturn(Optional.of(task(1, CleaningStatus.IN_PROGRESS, "00000000000007D1")));
        when(repo.complete(7, 33, "00000000000007D1", null)).thenReturn(1);
        service.complete(staff, 33, "00000000000007D1", "   ");
        verify(repo).complete(7, 33, "00000000000007D1", null);
    }
}
