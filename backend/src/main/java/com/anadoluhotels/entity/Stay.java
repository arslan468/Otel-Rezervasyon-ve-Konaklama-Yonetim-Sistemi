package com.anadoluhotels.entity;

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
 * ENTITY: dbo.stays tablosu. Ödev PDF'indeki karşılığı: Konaklama.
 *
 * Konaklama: check-in ile açılır (usp_check_in), check-out ile kapanır (usp_check_out, tek
 * transaction). Bu tabloya INSERT/UPDATE oda durumunu tr_stays_room_status ile değiştirir.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "stays")
public class Stay {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Konaklamanın rezervasyonu (bir rezervasyona bir konaklama).
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "reservation_id", nullable = false)
    private Reservation reservation;

    // Gerçek giriş zamanı.
    @Column(name = "actual_check_in_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant actualCheckInAt;

    // Gerçek çıkış zamanı; boşsa misafir hâlâ otelde.
    @Column(name = "actual_check_out_at", columnDefinition = "datetime2(3)")
    private Instant actualCheckOutAt;

    // Check-in'i yapan personel.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "check_in_staff_id", nullable = false)
    private Staff checkInStaff;

    // Check-out'u yapan personel.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "check_out_staff_id")
    private Staff checkOutStaff;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected Stay() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public Reservation getReservation() {
        return reservation;
    }

    public Instant getActualCheckInAt() {
        return actualCheckInAt;
    }

    public Instant getActualCheckOutAt() {
        return actualCheckOutAt;
    }

    public Staff getCheckInStaff() {
        return checkInStaff;
    }

    public Staff getCheckOutStaff() {
        return checkOutStaff;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
