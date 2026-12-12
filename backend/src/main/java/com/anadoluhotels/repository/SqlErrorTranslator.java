package com.anadoluhotels.repository;

import java.sql.SQLException;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;

import com.anadoluhotels.common.DomainException;

/**
 * SQL Server hatalarını API hata koduna (HTTP durum + code) çevirir.
 *
 * NE YAPAR: Stored procedure'lerimiz iş kuralı ihlalinde "THROW 510xx, N'Türkçe mesaj', 1" atar
 * (V005–V009). JDBC sürücüsü bunu SQLException olarak getirir; getErrorCode() = 51001 gibi numara.
 * Bu sınıf numarayı sözleşmedeki (docs/project-contract.md bölüm 9.1) koda eşler:
 *
 *   51001 -> 409 ROOM_UNAVAILABLE      (oda/gece çakışması, kilit alınamadı)
 *   51002 -> 410 HOLD_EXPIRED          (30 dakikalık ödeme süresi doldu)
 *   51003 -> 409 INVALID_STATUS        (durum makinesine aykırı işlem)
 *   51004 -> 400 PAYMENT_AMOUNT_MISMATCH
 *   51005 -> 400 CAPACITY_EXCEEDED
 *   51006 -> 409 SEASON_OVERLAP
 *   51007 -> 403 FORBIDDEN             (fn_actor_can_act / yetki)
 *   51008 -> 409 VERSION_CONFLICT
 *   51009 -> 409 IDEMPOTENCY_CONFLICT
 *   51010 -> 400 VALIDATION_ERROR
 *   2601/2627 (UNIQUE ihlali) -> 409 DUPLICATE ; 1205 (deadlock kurbanı) -> 409 CONCURRENCY_CONFLICT
 *
 * MESAJ: 510xx hatalarında mesaj bizim yazdığımız Türkçe metindir, kullanıcıya aynen gösterilir.
 * Diğer SQL hatalarında (yazım hatası, bağlantı vb.) SQL metni/tablo adı DIŞARI SIZMAMALI:
 * hata olduğu gibi bırakılır, GlobalExceptionHandler 500 INTERNAL_ERROR + traceId döner.
 * NEDEN hepsini "oda dolu" yapmıyoruz? Sözleşme açıkça istiyor: yanlış eşleme hatanın gerçek
 * nedenini gizler, hem kullanıcıyı hem bizi yanıltır.
 *
 * BAĞLANTILAR: ProcedureExecutor (çağırır), DomainException, GlobalExceptionHandler, SqlErrorTranslatorTest.
 */
@Component
public class SqlErrorTranslator {

    /**
     * Hata zincirinde (cause) bir SQLException arar ve eşlenebiliyorsa DomainException döndürür;
     * eşlenemiyorsa orijinal hatayı (RuntimeException olarak) döndürür. Çağıran "throw" eder.
     */
    public RuntimeException translate(Throwable error) {
        SQLException sql = findSqlException(error);
        if (sql != null) {
            DomainException mapped = map(sql.getErrorCode(), sql.getMessage());
            if (mapped != null) {
                return mapped;
            }
        }
        return error instanceof RuntimeException re ? re : new IllegalStateException(error);
    }

    /** Numara -> DomainException; tanınmayan numarada null. Paket içi: testte doğrudan çağrılır. */
    DomainException map(int errorNumber, String sqlMessage) {
        return switch (errorNumber) {
            case 51001 -> new DomainException(HttpStatus.CONFLICT, "ROOM_UNAVAILABLE", sqlMessage);
            case 51002 -> new DomainException(HttpStatus.GONE, "HOLD_EXPIRED", sqlMessage);
            case 51003 -> new DomainException(HttpStatus.CONFLICT, "INVALID_STATUS", sqlMessage);
            case 51004 -> new DomainException(HttpStatus.BAD_REQUEST, "PAYMENT_AMOUNT_MISMATCH", sqlMessage);
            case 51005 -> new DomainException(HttpStatus.BAD_REQUEST, "CAPACITY_EXCEEDED", sqlMessage);
            case 51006 -> new DomainException(HttpStatus.CONFLICT, "SEASON_OVERLAP", sqlMessage);
            case 51007 -> new DomainException(HttpStatus.FORBIDDEN, "FORBIDDEN", sqlMessage);
            case 51008 -> new DomainException(HttpStatus.CONFLICT, "VERSION_CONFLICT", sqlMessage);
            case 51009 -> new DomainException(HttpStatus.CONFLICT, "IDEMPOTENCY_CONFLICT", sqlMessage);
            case 51010 -> new DomainException(HttpStatus.BAD_REQUEST, "VALIDATION_ERROR", sqlMessage);
            // Sistem hataları: mesajları SQL ayrıntısı içerir, kullanıcıya genel metin gösterilir.
            case 2601, 2627 -> new DomainException(HttpStatus.CONFLICT, "DUPLICATE",
                    "Bu kayıt zaten var (benzersizlik kuralı).");
            case 1205 -> new DomainException(HttpStatus.CONFLICT, "CONCURRENCY_CONFLICT",
                    "Aynı anda yapılan başka bir işlemle çakıştı; lütfen tekrar deneyin.");
            default -> null;
        };
    }

    private static SQLException findSqlException(Throwable t) {
        // Spring hatayı DataAccessException içine sarar; asıl SQLException cause zincirindedir.
        // Sonsuz döngüye karşı derinlik sınırı (cause kendine işaret edebilir).
        Throwable current = t;
        for (int depth = 0; current != null && depth < 10; depth++) {
            if (current instanceof SQLException sql) {
                return sql;
            }
            current = current.getCause();
        }
        return null;
    }
}
