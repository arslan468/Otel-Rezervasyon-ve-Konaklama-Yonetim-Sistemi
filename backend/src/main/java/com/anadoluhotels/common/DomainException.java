package com.anadoluhotels.common;

import org.springframework.http.HttpStatus;

/**
 * İş kuralı ihlallerini HTTP durumu ve makine-okunur hata koduyla taşıyan istisna.
 *
 * NE YAPAR: Servis katmanı bir kural bozulduğunda (oda dolu, rezervasyon bulunamadı, geçersiz tarih)
 * bunu fırlatır; GlobalExceptionHandler.handleDomain yakalayıp ApiError'a çevirir.
 *
 * NEDEN RuntimeException: Checked exception olsaydı her metot imzasına "throws" yazmak gerekirdi.
 * Ayrıca Spring'in @Transactional'ı RuntimeException'da işlemi otomatik ROLLBACK eder;
 * yani kural bozulunca yarım kalan veritabanı yazmaları geri alınır.
 *
 * BAĞLANTILAR: ApiError.code alanı buradaki code'dan gelir; frontend bu koda göre mesaj seçer.
 */
public class DomainException extends RuntimeException {

    private final HttpStatus status;   // Yanıtın HTTP durumu (404, 409, 400 ...)
    private final String code;         // Ör. ROOM_UNAVAILABLE, NOT_FOUND

    public DomainException(HttpStatus status, String code, String message) {
        super(message);                // message: kullanıcıya gösterilecek Türkçe açıklama
        this.status = status;
        this.code = code;
    }

    public HttpStatus getStatus() {
        return status;
    }

    public String getCode() {
        return code;
    }

    // Kısa yol fabrika metotları: kodda "new DomainException(HttpStatus.CONFLICT, ...)" yerine
    // DomainException.conflict(...) yazılır; okunurluk artar, status yanlış seçilmez.

    // 404: istenen kayıt yok (ör. olmayan rezervasyon id'si).
    public static DomainException notFound(String message) {
        return new DomainException(HttpStatus.NOT_FOUND, "NOT_FOUND", message);
    }

    // 409: istek geçerli ama mevcut durumla çakışıyor (ör. oda o tarihlerde dolu,
    // ileride SQL 51001 hatası da buna eşlenecek).
    public static DomainException conflict(String code, String message) {
        return new DomainException(HttpStatus.CONFLICT, code, message);
    }

    // 400: istek kendi içinde hatalı (ör. check_out <= check_in).
    public static DomainException badRequest(String code, String message) {
        return new DomainException(HttpStatus.BAD_REQUEST, code, message);
    }
}
