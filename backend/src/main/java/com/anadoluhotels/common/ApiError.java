package com.anadoluhotels.common;

import java.time.Instant;
import java.util.List;

/**
 * Bütün hata yanıtlarının ortak biçimi (sözleşme bölüm 9.1).
 *
 * @param timestamp   hatanın oluştuğu an (UTC)
 * @param status      HTTP durum kodu
 * @param code        makine tarafından okunacak hata kodu, ör. ROOM_UNAVAILABLE
 * @param message     kullanıcıya gösterilecek Türkçe mesaj
 * @param fieldErrors alan doğrulama hataları
 * @param traceId     sunucunun ürettiği iz kimliği
 */
public record ApiError(
        Instant timestamp,
        int status,
        String code,
        String message,
        List<FieldError> fieldErrors,
        String traceId) {

    public record FieldError(String field, String message) {
    }
}
