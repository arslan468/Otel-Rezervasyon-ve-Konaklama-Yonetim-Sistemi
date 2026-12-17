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
 * ENTITY: dbo.staff tablosu. Ödev PDF'indeki karşılığı: Personel.
 *
 * Otel personeli. Görev RECEPTION / HOUSEKEEPING / MANAGER; yönetici (MANAGER) dışındakilerin oteli
 * zorunlu (CK_staff_hotel_required).
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "staff")
public class Staff {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Çalıştığı otel; yönetici için boş olabilir.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "hotel_id")
    private Hotel hotel;

    // Ad.
    @Column(name = "first_name", columnDefinition = "nvarchar(80)", nullable = false)
    private String firstName;

    // Soyad.
    @Column(name = "last_name", columnDefinition = "nvarchar(80)", nullable = false)
    private String lastName;

    // RECEPTION (resepsiyon), HOUSEKEEPING (kat görevlisi), MANAGER (yönetici).
    @Column(name = "job_title", columnDefinition = "varchar(20)", nullable = false)
    private String jobTitle;

    // Telefon.
    @Column(name = "phone", columnDefinition = "nvarchar(25)")
    private String phone;

    // İşe giriş tarihi.
    @Column(name = "hire_date", columnDefinition = "date", nullable = false)
    private LocalDate hireDate;

    // Pasif personel giriş yapamaz.
    @Column(name = "is_active", columnDefinition = "bit", nullable = false)
    private Boolean active;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected Staff() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public Hotel getHotel() {
        return hotel;
    }

    public String getFirstName() {
        return firstName;
    }

    public String getLastName() {
        return lastName;
    }

    public String getJobTitle() {
        return jobTitle;
    }

    public String getPhone() {
        return phone;
    }

    public LocalDate getHireDate() {
        return hireDate;
    }

    public Boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
