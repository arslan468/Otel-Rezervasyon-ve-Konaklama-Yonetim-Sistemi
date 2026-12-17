package com.anadoluhotels.entity;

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
 * ENTITY: dbo.reservations tablosu. Ödev PDF'indeki karşılığı: Rezervasyon.
 *
 * Rezervasyon. Gecelere bölünmüş hâli reservation_nights'tadır; aynı oda + gece için ikinci kaydı
 * tr_reservations_inventory ve room_night_locks birincil anahtarı engeller (ödevin en önemli
 * kuralı).
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "reservations")
public class Reservation {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Misafire gösterilen kod (AHyyMMdd-00001).
    @Column(name = "reservation_code", columnDefinition = "varchar(20)", nullable = false)
    private String reservationCode;

    // Rezervasyonu yapan misafir.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "booker_guest_id", nullable = false)
    private Guest bookerGuest;

    // Ayrılan oda.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "room_id", nullable = false)
    private Room room;

    // Giriş tarihi (ilk gece).
    @Column(name = "check_in_date", columnDefinition = "date", nullable = false)
    private LocalDate checkInDate;

    // Çıkış tarihi (son gece dahil değil).
    @Column(name = "check_out_date", columnDefinition = "date", nullable = false)
    private LocalDate checkOutDate;

    // Kişi sayısı; oda tipi kapasitesini aşamaz.
    @Column(name = "party_size", columnDefinition = "tinyint", nullable = false)
    private Short partySize;

    // PENDING (beklemede), CONFIRMED (onaylı), CANCELLED (iptal), COMPLETED (tamamlandı) ve EXPIRED, CHECKED_IN, NO_SHOW.
    @Column(name = "status", columnDefinition = "varchar(20)", nullable = false)
    private String status;

    // Ödenmezse blokajın düşeceği an (30 dk).
    @Column(name = "hold_expires_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant holdExpiresAt;

    // Ödeme ile onaylandığı an.
    @Column(name = "confirmed_at", columnDefinition = "datetime2(3)")
    private Instant confirmedAt;

    // İptal anı.
    @Column(name = "cancelled_at", columnDefinition = "datetime2(3)")
    private Instant cancelledAt;

    // İptal gerekçesi.
    @Column(name = "cancellation_reason", columnDefinition = "nvarchar(300)")
    private String cancellationReason;

    // İşlemi yapan hesap.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "created_by_user_id", nullable = false)
    private UserAccountEntity createdBy;

    // Oluşturma tarihi (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected Reservation() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public String getReservationCode() {
        return reservationCode;
    }

    public Guest getBookerGuest() {
        return bookerGuest;
    }

    public Room getRoom() {
        return room;
    }

    public LocalDate getCheckInDate() {
        return checkInDate;
    }

    public LocalDate getCheckOutDate() {
        return checkOutDate;
    }

    public Short getPartySize() {
        return partySize;
    }

    public String getStatus() {
        return status;
    }

    public Instant getHoldExpiresAt() {
        return holdExpiresAt;
    }

    public Instant getConfirmedAt() {
        return confirmedAt;
    }

    public Instant getCancelledAt() {
        return cancelledAt;
    }

    public String getCancellationReason() {
        return cancellationReason;
    }

    public UserAccountEntity getCreatedBy() {
        return createdBy;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
