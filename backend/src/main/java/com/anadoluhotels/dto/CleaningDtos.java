package com.anadoluhotels.dto;

import java.time.Instant;

import com.anadoluhotels.common.DomainEnums.CleaningStatus;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

/**
 * Temizlik işleri ekranının istek/yanıt kayıtları (sözleşme 9.3 CleaningTaskResponse).
 *
 * YAŞAM DÖNGÜSÜ: check-out -> V007 tr_stays_room_status PENDING bir iş açar (oda CLEANING)
 *   -> resepsiyon bir kat görevlisi atayıp başlatır (IN_PROGRESS) -> bitince DONE
 *   -> V008 tr_cleaning_tasks_room_status odayı AVAILABLE yapar.
 * version: cleaning_tasks.row_version (onaltılık). İki resepsiyonist aynı işi aynı anda
 * güncellemeye çalışırsa ikincisi 409 VERSION_CONFLICT alır (iyimser kilitleme).
 *
 * BAĞLANTILAR: CleaningController, CleaningService, CleaningRepository, V002 cleaning_tasks, V008 trigger'ı.
 */
public final class CleaningDtos {

    private CleaningDtos() {
    }

    public record CleaningTaskResponse(int id, int hotelId, int roomId, String roomNumber, Integer assignedStaffId,
                                       String assignedStaffName, CleaningStatus status, String notes,
                                       Instant createdAt, Instant startedAt, Instant completedAt, String version) {
    }

    /** Başlatma: hangi kat görevlisi? Trigger, o otelin AKTİF HOUSEKEEPING personeli mi diye bakar (51010). */
    public record StartCleaningRequest(@NotNull Integer assignedStaffId, @NotBlank String version) {
    }

    /** Bitirme: notes isteğe bağlı (ör. "minibar eksik"), 300 karakter = sütun uzunluğu. */
    public record CompleteCleaningRequest(@NotBlank String version, @Size(max = 300) String notes) {
    }

    /** Atama listesindeki kat görevlisi. */
    public record HousekeeperResponse(int id, String fullName) {
    }
}
