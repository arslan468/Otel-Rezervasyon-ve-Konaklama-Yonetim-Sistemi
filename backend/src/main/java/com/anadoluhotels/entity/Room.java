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
 * ENTITY: dbo.rooms tablosu. Ödev PDF'indeki karşılığı: Oda.
 *
 * Fiziksel oda. status sütununu uygulama yazmaz: check-in/check-out ve temizlik trigger'ları
 * (tr_stays_room_status, tr_cleaning_tasks_room_status) yönetir; yönetici yalnız bakım aç/kapa
 * yapar.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "rooms")
public class Room {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Odanın tipi (FK_rooms_room_type); otel tip üzerinden bulunur (3NF: otel burada tekrar edilmez).
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "room_type_id", nullable = false)
    private RoomType roomType;

    // Oda numarası; tip içinde benzersiz (UQ_rooms_type_number).
    @Column(name = "room_number", columnDefinition = "varchar(10)", nullable = false)
    private String roomNumber;

    // Kat.
    @Column(name = "floor_number", columnDefinition = "smallint", nullable = false)
    private Short floorNumber;

    // Hizmete giriş; doluluk raporunda kapasite bu tarihten sayılır.
    @Column(name = "opened_on", columnDefinition = "date", nullable = false)
    private LocalDate openedOn;

    // AVAILABLE (boş) / OCCUPIED (dolu) / CLEANING (temizlikte) / MAINTENANCE (bakımda).
    @Column(name = "status", columnDefinition = "varchar(20)", nullable = false)
    private String status;

    // Pasif oda satılmaz.
    @Column(name = "is_active", columnDefinition = "bit", nullable = false)
    private Boolean active;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected Room() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public RoomType getRoomType() {
        return roomType;
    }

    public String getRoomNumber() {
        return roomNumber;
    }

    public Short getFloorNumber() {
        return floorNumber;
    }

    public LocalDate getOpenedOn() {
        return openedOn;
    }

    public String getStatus() {
        return status;
    }

    public Boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
