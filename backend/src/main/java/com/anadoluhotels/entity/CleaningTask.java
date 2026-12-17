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
 * ENTITY: dbo.cleaning_tasks tablosu. Ödev PDF'indeki karşılığı: TemizlikKaydi.
 *
 * Temizlik işi. Check-out'tan sonra oda CLEANING olur; iş DONE olunca tr_cleaning_tasks_room_status
 * odayı AVAILABLE yapar.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "cleaning_tasks")
public class CleaningTask {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Temizlenecek oda.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "room_id", nullable = false)
    private Room room;

    // Atanan kat görevlisi.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "assigned_staff_id")
    private Staff assignedStaff;

    // İşi açan personel.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "created_by_staff_id", nullable = false)
    private Staff createdByStaff;

    // PENDING / IN_PROGRESS / DONE.
    @Column(name = "status", columnDefinition = "varchar(15)", nullable = false)
    private String status;

    // Not.
    @Column(name = "notes", columnDefinition = "nvarchar(300)")
    private String notes;

    // Açılış tarihi.
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // Başlama zamanı.
    @Column(name = "started_at", columnDefinition = "datetime2(3)")
    private Instant startedAt;

    // Bitiş zamanı (son temizlik tarihi; vw_room_operational_status).
    @Column(name = "completed_at", columnDefinition = "datetime2(3)")
    private Instant completedAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected CleaningTask() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public Room getRoom() {
        return room;
    }

    public Staff getAssignedStaff() {
        return assignedStaff;
    }

    public Staff getCreatedByStaff() {
        return createdByStaff;
    }

    public String getStatus() {
        return status;
    }

    public String getNotes() {
        return notes;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getStartedAt() {
        return startedAt;
    }

    public Instant getCompletedAt() {
        return completedAt;
    }
}
