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
 * ENTITY: dbo.room_types tablosu. Ödev PDF'indeki karşılığı: OdaTipi.
 *
 * Oda tipi: standart, deluxe, suit. Her otelde her tipten bir kayıt (UQ_room_types_hotel_code).
 * Sezon fiyatı olmayan gecelerde base_price uygulanır (fn_night_prices).
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "room_types")
public class RoomType {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Tipin ait olduğu otel (FK_room_types_hotel).
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "hotel_id", nullable = false)
    private Hotel hotel;

    // STANDARD / DELUXE / SUITE (CK_room_types_code).
    @Column(name = "code", columnDefinition = "varchar(20)", nullable = false)
    private String code;

    // Ekranda görünen ad.
    @Column(name = "name", columnDefinition = "nvarchar(80)", nullable = false)
    private String name;

    // En çok kişi sayısı (1-10); rezervasyonda party_size bunu aşamaz.
    @Column(name = "capacity", columnDefinition = "tinyint", nullable = false)
    private Short capacity;

    // Açıklama.
    @Column(name = "description", columnDefinition = "nvarchar(1000)", nullable = false)
    private String description;

    // Temel gecelik fiyat (TL).
    @Column(name = "base_price", columnDefinition = "decimal(12,2)", nullable = false)
    private BigDecimal basePrice;

    // Pasif tip satışa kapalı.
    @Column(name = "is_active", columnDefinition = "bit", nullable = false)
    private Boolean active;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected RoomType() {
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

    public Short getCapacity() {
        return capacity;
    }

    public String getDescription() {
        return description;
    }

    public BigDecimal getBasePrice() {
        return basePrice;
    }

    public Boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
