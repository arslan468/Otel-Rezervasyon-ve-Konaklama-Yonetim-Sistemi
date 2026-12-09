package com.anadoluhotels.common;

import java.time.Instant;
import java.util.List;

/**
 * Bütün hata yanıtlarının ortak biçimi (docs/project-contract.md bölüm 9.1).
 *
 * NE YAPAR: GlobalExceptionHandler her hatayı bu kayda çevirir; Jackson bunu JSON'a dönüştürür.
 * Örnek: {"timestamp":"...","status":409,"code":"ROOM_UNAVAILABLE","message":"...","fieldErrors":[],"traceId":"..."}
 *
 * NEDEN: Frontend tek bir hata biçimini işler; code alanı sabit olduğu için mesaj metni
 * değişse bile ekran mantığı bozulmaz. traceId sayesinde kullanıcı şikâyeti log'la eşleştirilir.
 *
 * @param timestamp   hatanın oluştuğu an (UTC, ClockConfig'ten)
 * @param status      HTTP durum kodu
 * @param code        makine tarafından okunacak hata kodu, ör. ROOM_UNAVAILABLE
 * @param message     kullanıcıya gösterilecek Türkçe mesaj (SQL/stacktrace içermez)
 * @param fieldErrors alan doğrulama hataları (yalnızca VALIDATION_ERROR'da dolu)
 * @param traceId     sunucunun ürettiği iz kimliği (UUID), loglarda aranır
 */
public record ApiError(
        Instant timestamp,
        int status,
        String code,
        String message,
        List<FieldError> fieldErrors,
        String traceId) {

    // Tek bir alanın hatası: hangi alan (ör. "checkIn") ve neden (ör. "boş olamaz").
    public record FieldError(String field, String message) {
    }
}
