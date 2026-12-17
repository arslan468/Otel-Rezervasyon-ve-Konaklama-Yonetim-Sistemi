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
 * ENTITY: dbo.payments tablosu. Ödev PDF'indeki karşılığı: Odeme.
 *
 * Ödeme satırı. Bir ödeme işlemi (payment_operations) birden çok parçaya bölünebilir (ör. nakit +
 * kart). Rezervasyon ödemesinde stay boştur, check-out tahsilatında doludur. Değişiklikler
 * tr_payments_audit ile audit_logs'a yazılır.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "payments")
public class Payment {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Check-out tahsilatıysa konaklama.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "stay_id")
    private Stay stay;

    // CHARGE (tahsilat) veya REFUND (iade) (CK_payments_entry_type).
    @Column(name = "entry_type", columnDefinition = "varchar(10)", nullable = false)
    private String entryType;

    // Tutar (TL).
    @Column(name = "amount", columnDefinition = "decimal(12,2)", nullable = false)
    private BigDecimal amount;

    // Tahsil eden personel (online ödemede boş).
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "received_by_staff_id")
    private Staff receivedByStaff;

    // Ödeme tarihi (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // Demo ödeme: gerçek tahsilat yapılmaz.
    @Column(name = "is_demo", columnDefinition = "bit", nullable = false)
    private Boolean demo;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected Payment() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public Stay getStay() {
        return stay;
    }

    public String getEntryType() {
        return entryType;
    }

    public BigDecimal getAmount() {
        return amount;
    }

    public Staff getReceivedByStaff() {
        return receivedByStaff;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Boolean isDemo() {
        return demo;
    }
}
