package com.anadoluhotels.common;

import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.HttpRequestMethodNotSupportedException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.method.annotation.HandlerMethodValidationException;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.servlet.resource.NoResourceFoundException;

/**
 * Bütün controller'lardan fırlayan hataları tek bir yerde yakalayıp ApiError JSON'una çevirir.
 *
 * NE YAPAR: @RestControllerAdvice, Spring'e "controller'larda yakalanmayan istisnalar buraya gelsin"
 * der. Hata türüne göre uygun @ExceptionHandler metodu seçilir (en özel tür önce eşleşir).
 *
 * NEDEN: (1) Frontend her hatada aynı biçimi alır (ApiError), ekranda code'a göre mesaj gösterir.
 * (2) GÜVENLİK: SQL metni, tablo adı veya stacktrace ASLA yanıta konmaz; saldırgan şemayı öğrenemez.
 * Ayrıntı sadece sunucu loguna traceId ile yazılır; kullanıcı traceId'yi bildirirse log'da bulunur.
 *
 * BAĞLANTILAR: DomainException (servis katmanının fırlattığı iş kuralı hataları), ApiError (yanıt biçimi),
 * ClockConfig (zaman damgası). 5. günde SQL Server'ın THROW ile ürettiği özel hata kodları
 * (51001 = oda dolu / çakışma, ... 51010) burada uygun HTTP koduna (409 vb.) eşlenecek.
 * Test: src/test/.../GlobalExceptionHandlerTest.
 */
@RestControllerAdvice
public class GlobalExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(GlobalExceptionHandler.class);

    // Zaman damgası için inject edilen saat (ClockConfig); testte sabit saat verilir.
    private final Clock clock;

    public GlobalExceptionHandler(Clock clock) {
        this.clock = clock;
    }

    // İş kuralı ihlali: servis katmanı bilerek fırlattı; status ve code istisnanın içinde hazır.
    // Örn. DomainException.conflict("ROOM_UNAVAILABLE", ...) -> 409.
    @ExceptionHandler(DomainException.class)
    public ResponseEntity<ApiError> handleDomain(DomainException ex) {
        return build(ex.getStatus(), ex.getCode(), ex.getMessage(), List.of());
    }

    // @Valid ile işaretli istek gövdesi doğrulamayı geçemedi (ör. @NotBlank alan boş).
    // Her hatalı alan fieldErrors listesine eklenir; frontend ilgili input'un altında gösterir.
    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ApiError> handleValidation(MethodArgumentNotValidException ex) {
        List<ApiError.FieldError> fields = ex.getBindingResult().getFieldErrors().stream()
                .map(f -> new ApiError.FieldError(f.getField(), f.getDefaultMessage()))
                .toList();
        return build(HttpStatus.BAD_REQUEST, "VALIDATION_ERROR", "Gönderilen alanlarda hata var.", fields);
    }

    // 9. gün (Efe): query parametresi eksik (ör. /availability?hotelId= yok), yanlış tipte
    // (hotelId=abc, tarih 20-12-2026) ya da @Min/@Max ihlali (partySize=0) veya bozuk JSON gövdesi.
    // Hepsi istemci hatasıdır: 500 değil 400 VALIDATION_ERROR. Alan adı fieldErrors'a yazılır.
    @ExceptionHandler(MissingServletRequestParameterException.class)
    public ResponseEntity<ApiError> handleMissingParam(MissingServletRequestParameterException ex) {
        return build(HttpStatus.BAD_REQUEST, "VALIDATION_ERROR", "Eksik parametre.",
                List.of(new ApiError.FieldError(ex.getParameterName(), "zorunlu")));
    }

    @ExceptionHandler(MethodArgumentTypeMismatchException.class)
    public ResponseEntity<ApiError> handleTypeMismatch(MethodArgumentTypeMismatchException ex) {
        return build(HttpStatus.BAD_REQUEST, "VALIDATION_ERROR", "Parametre biçimi hatalı.",
                List.of(new ApiError.FieldError(ex.getName(), "geçersiz değer")));
    }

    @ExceptionHandler(HandlerMethodValidationException.class)
    public ResponseEntity<ApiError> handleMethodValidation(HandlerMethodValidationException ex) {
        List<ApiError.FieldError> fields = ex.getParameterValidationResults().stream()
                .flatMap(r -> r.getResolvableErrors().stream()
                        .map(e -> new ApiError.FieldError(r.getMethodParameter().getParameterName(),
                                e.getDefaultMessage())))
                .toList();
        return build(HttpStatus.BAD_REQUEST, "VALIDATION_ERROR", "Gönderilen alanlarda hata var.", fields);
    }

    @ExceptionHandler(HttpMessageNotReadableException.class)
    public ResponseEntity<ApiError> handleUnreadable(HttpMessageNotReadableException ex) {
        return build(HttpStatus.BAD_REQUEST, "VALIDATION_ERROR", "İstek gövdesi okunamadı (geçersiz JSON).", List.of());
    }

    // Var olmayan adres (ör. yanlış yazılmış /api/v1/...): 500 değil 404 olmalı. Spring 6.1+ eşleşmeyen
    // yolu statik dosya sanıp NoResourceFoundException fırlatır; aşağıdaki genel Exception yakalayıcısı
    // bunu "beklenmeyen hata" sayıyordu. 16. günde Postman uçtan uca testi yakaladı.
    @ExceptionHandler(NoResourceFoundException.class)
    public ResponseEntity<ApiError> handleNoResource(NoResourceFoundException ex) {
        return build(HttpStatus.NOT_FOUND, "NOT_FOUND", "İstenen adres bulunamadı.", List.of());
    }

    // Adres var ama yöntem yanlış (ör. POST yerine GET): 405. Aynı nedenle 500'e düşmesin.
    @ExceptionHandler(HttpRequestMethodNotSupportedException.class)
    public ResponseEntity<ApiError> handleMethodNotSupported(HttpRequestMethodNotSupportedException ex) {
        return build(HttpStatus.METHOD_NOT_ALLOWED, "METHOD_NOT_ALLOWED", "Bu adres bu HTTP yöntemini desteklemiyor.", List.of());
    }

    // Beklenmeyen her şey (NullPointer, SQL hatası vb.) en son buraya düşer.
    // Gerçek mesaj sadece loga yazılır; kullanıcıya genel bir Türkçe mesaj + traceId döner.
    @ExceptionHandler(Exception.class)
    public ResponseEntity<ApiError> handleUnexpected(Exception ex) {
        String traceId = UUID.randomUUID().toString();
        log.error("Beklenmeyen hata traceId={}", traceId, ex);
        ApiError body = new ApiError(Instant.now(clock), 500, "INTERNAL_ERROR",
                "Beklenmeyen bir hata oluştu.", List.of(), traceId);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR).body(body);
    }

    // Ortak yardımcı: ApiError'ı kurar, her yanıta yeni bir traceId verir.
    private ResponseEntity<ApiError> build(HttpStatus status, String code, String message,
                                           List<ApiError.FieldError> fields) {
        ApiError body = new ApiError(Instant.now(clock), status.value(), code, message, fields,
                UUID.randomUUID().toString());
        return ResponseEntity.status(status).body(body);
    }
}
