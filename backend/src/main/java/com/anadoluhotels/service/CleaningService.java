package com.anadoluhotels.service;

import java.util.List;

import org.springframework.stereotype.Service;

import com.anadoluhotels.common.DomainEnums.CleaningStatus;
import com.anadoluhotels.common.DomainException;
import com.anadoluhotels.dto.CleaningDtos.CleaningTaskResponse;
import com.anadoluhotels.dto.CleaningDtos.HousekeeperResponse;
import com.anadoluhotels.repository.CleaningRepository;
import com.anadoluhotels.security.UserAccount;

/**
 * Temizlik işleri iş akışı (resepsiyon ekranı).
 *
 * NE YAPAR:
 *   - list / housekeepers : otel kapsamı ReceptionService.resolveHotel ile aynı kural.
 *   - start / complete    : işi bulur, otel yetkisini kontrol eder (başka otel -> 404), UPDATE'i
 *                           dener. 0 satır etkilendiyse NEDENİNİ söyler:
 *                             * sürüm farklı   -> 409 VERSION_CONFLICT ("başkası güncelledi, listeyi yenileyin")
 *                             * durum uygun değil -> 409 INVALID_STATUS (ör. bitmiş işi başlatmak)
 * Trigger hataları (DONE geri alınamaz 51003, kat görevlisi değil 51010) SqlErrorTranslator'dan
 * 409/400 olarak gelir.
 * BAĞLANTILAR: CleaningController, CleaningRepository, ReceptionService (otel kapsamı), CleaningServiceTest.
 */
@Service
public class CleaningService {

    private final CleaningRepository cleaning;

    public CleaningService(CleaningRepository cleaning) {
        this.cleaning = cleaning;
    }

    public List<CleaningTaskResponse> list(UserAccount actor, Integer hotelId, CleaningStatus status) {
        return cleaning.list(ReceptionService.resolveHotel(actor, hotelId), status);
    }

    public List<HousekeeperResponse> housekeepers(UserAccount actor, Integer hotelId) {
        return cleaning.housekeepers(ReceptionService.resolveHotel(actor, hotelId));
    }

    public CleaningTaskResponse start(UserAccount actor, int taskId, int staffId, String version) {
        requireTask(actor, taskId);
        int changed = cleaning.start(actor.id(), taskId, staffId, version);
        return afterUpdate(taskId, changed, version, CleaningStatus.PENDING);
    }

    public CleaningTaskResponse complete(UserAccount actor, int taskId, String version, String notes) {
        requireTask(actor, taskId);
        String cleanNotes = notes == null || notes.isBlank() ? null : notes.strip();
        int changed = cleaning.complete(actor.id(), taskId, version, cleanNotes);
        return afterUpdate(taskId, changed, version, CleaningStatus.IN_PROGRESS);
    }

    private CleaningTaskResponse requireTask(UserAccount actor, int taskId) {
        CleaningTaskResponse task = cleaning.find(taskId)
                .orElseThrow(() -> DomainException.notFound("Temizlik işi bulunamadı."));
        if (!ReceptionService.canUseHotel(actor, task.hotelId())) {
            throw DomainException.notFound("Temizlik işi bulunamadı.");
        }
        return task;
    }

    /**
     * UPDATE sonrası güncel satırı döner; 0 satırsa sebebi ayırt eder. Paket içi: testte denenir.
     * Not: sürüm karşılaştırması büyük/küçük harf duyarsız (istemci "07d1" de gönderebilir).
     */
    CleaningTaskResponse afterUpdate(int taskId, int changed, String sentVersion, CleaningStatus expectedStatus) {
        CleaningTaskResponse now = cleaning.find(taskId)
                .orElseThrow(() -> DomainException.notFound("Temizlik işi bulunamadı."));
        if (changed == 1) {
            return now;
        }
        if (!now.version().equalsIgnoreCase(sentVersion)) {
            throw DomainException.conflict("VERSION_CONFLICT",
                    "Bu iş siz bakarken başka biri tarafından güncellendi; listeyi yenileyin.");
        }
        throw DomainException.conflict("INVALID_STATUS",
                "Bu işlem yalnızca " + expectedStatus + " durumundaki işe yapılabilir (şu an " + now.status() + ").");
    }
}
