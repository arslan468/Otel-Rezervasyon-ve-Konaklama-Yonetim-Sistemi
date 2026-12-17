package com.anadoluhotels.entity;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;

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
 * ENTITY: dbo.season_prices tablosu. Ödev PDF'indeki karşılığı: SezonFiyati.
 *
 * Sezon fiyatı: [start_date, end_date) aralığındaki gecelerde base_price yerine geçer. Aynı tipte
 * aktif sezonların çakışmasını tr_season_prices_validate engeller.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "season_prices")
public class SeasonPrice {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Fiyatın geçerli olduğu oda tipi.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "room_type_id", nullable = false)
    private RoomType roomType;

    // Sezon adı (ör. Yılbaşı).
    @Column(name = "name", columnDefinition = "nvarchar(80)", nullable = false)
    private String name;

    // İlk gece (dahil).
    @Column(name = "start_date", columnDefinition = "date", nullable = false)
    private LocalDate startDate;

    // Bitiş (dahil değil).
    @Column(name = "end_date", columnDefinition = "date", nullable = false)
    private LocalDate endDate;

    // Gecelik fiyat (TL).
    @Column(name = "nightly_price", columnDefinition = "decimal(12,2)", nullable = false)
    private BigDecimal nightlyPrice;

    // Pasif sezon hesaba katılmaz.
    @Column(name = "is_active", columnDefinition = "bit", nullable = false)
    private Boolean active;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected SeasonPrice() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public RoomType getRoomType() {
        return roomType;
    }

    public String getName() {
        return name;
    }

    public LocalDate getStartDate() {
        return startDate;
    }

    public LocalDate getEndDate() {
        return endDate;
    }

    public BigDecimal getNightlyPrice() {
        return nightlyPrice;
    }

    public Boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
