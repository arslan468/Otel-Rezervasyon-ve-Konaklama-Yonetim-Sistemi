package com.anadoluhotels.entity;

import java.math.BigDecimal;
import java.time.Instant;

import org.hibernate.annotations.Immutable;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;

/**
 * ENTITY: dbo.extra_services tablosu. Ödev PDF'indeki karşılığı: EkHizmet.
 *
 * Ek hizmet kataloğu (kahvaltı, spa, otopark, oda servisi). Fiyat değişikliği geçmişi etkilemez;
 * kullanım anındaki fiyat stay_services'e kopyalanır.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "extra_services")
public class ExtraService {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Hizmetin sunulduğu otel.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "hotel_id", nullable = false)
    private Hotel hotel;

    // Kalıcı hizmet kodu (ör. SPA_60); otel içinde benzersiz.
    @Column(name = "code", columnDefinition = "varchar(30)", nullable = false)
    private String code;

    // Hizmet adı.
    @Column(name = "name", columnDefinition = "nvarchar(80)", nullable = false)
    private String name;

    // Birim fiyat (TL).
    @Column(name = "unit_price", columnDefinition = "decimal(12,2)", nullable = false)
    private BigDecimal unitPrice;

    // Pasif hizmet eklenemez.
    @Column(name = "is_active", columnDefinition = "bit", nullable = false)
    private Boolean active;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected ExtraService() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public Hotel getHotel() {
        return hotel;
    }

    public String getCode() {
        return code;
    }

    public String getName() {
        return name;
    }

    public BigDecimal getUnitPrice() {
        return unitPrice;
    }

    public Boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
