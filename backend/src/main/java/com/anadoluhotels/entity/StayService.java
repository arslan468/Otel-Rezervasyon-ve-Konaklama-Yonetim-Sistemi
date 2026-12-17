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
 * ENTITY: dbo.stay_services tablosu. Ödev PDF'indeki karşılığı: KonaklamaHizmeti.
 *
 * Konaklamaya eklenen hizmet satırı (usp_add_stay_service). Hatalı satır silinmez, VOID yapılır
 * (usp_void_stay_service); hesap (fn_stay_bill) yalnız ACTIVE satırları toplar.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "stay_services")
public class StayService {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Hangi konaklamanın hesabı.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "stay_id", nullable = false)
    private Stay stay;

    // Hangi hizmet.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "extra_service_id", nullable = false)
    private ExtraService extraService;

    // Adet.
    @Column(name = "quantity", columnDefinition = "int", nullable = false)
    private Integer quantity;

    // O anki birim fiyat (katalogdan kopya).
    @Column(name = "unit_price", columnDefinition = "decimal(12,2)", nullable = false)
    private BigDecimal unitPrice;

    // Hizmet tarihi.
    @Column(name = "served_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant servedAt;

    // Ekleyen personel.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "added_by_staff_id", nullable = false)
    private Staff addedByStaff;

    // ACTIVE veya VOID.
    @Column(name = "status", columnDefinition = "varchar(10)", nullable = false)
    private String status;

    // İptal gerekçesi.
    @Column(name = "void_reason", columnDefinition = "nvarchar(300)")
    private String voidReason;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected StayService() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public Stay getStay() {
        return stay;
    }

    public ExtraService getExtraService() {
        return extraService;
    }

    public Integer getQuantity() {
        return quantity;
    }

    public BigDecimal getUnitPrice() {
        return unitPrice;
    }

    public Instant getServedAt() {
        return servedAt;
    }

    public Staff getAddedByStaff() {
        return addedByStaff;
    }

    public String getStatus() {
        return status;
    }

    public String getVoidReason() {
        return voidReason;
    }
}
