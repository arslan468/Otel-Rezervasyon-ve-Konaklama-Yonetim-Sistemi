package com.anadoluhotels.entity;

import java.time.Instant;
import java.time.LocalTime;

import org.hibernate.annotations.Immutable;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * ENTITY: dbo.hotels tablosu. Ödev PDF'indeki karşılığı: (PDF'te yok; çoklu otel ek puanı).
 *
 * Zincirin bir oteli. Oda tipleri, ek hizmetler ve personel otele bağlıdır; resepsiyonist yalnız
 * kendi otelini görür (fn_actor_can_act).
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "hotels")
public class Hotel {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Kalıcı otel kodu (IST, ANK, SIV, CNK); UQ_hotels_code.
    @Column(name = "code", columnDefinition = "varchar(10)", nullable = false)
    private String code;

    // Otel adı (Türkçe karakter için nvarchar).
    @Column(name = "name", columnDefinition = "nvarchar(120)", nullable = false)
    private String name;

    // Şehir; misafir aramasında gösterilir.
    @Column(name = "city", columnDefinition = "nvarchar(60)", nullable = false)
    private String city;

    // Açık adres.
    @Column(name = "address", columnDefinition = "nvarchar(300)", nullable = false)
    private String address;

    // İletişim telefonu.
    @Column(name = "phone", columnDefinition = "nvarchar(25)", nullable = false)
    private String phone;

    // İletişim e-postası.
    @Column(name = "contact_email", columnDefinition = "nvarchar(254)", nullable = false)
    private String contactEmail;

    // Tanıtım metni.
    @Column(name = "description", columnDefinition = "nvarchar(2000)", nullable = false)
    private String description;

    // Standart giriş saati (14:00).
    @Column(name = "check_in_time", columnDefinition = "time(0)", nullable = false)
    private LocalTime checkInTime;

    // Standart çıkış saati (12:00); geç çıkış ücretinin sınırı.
    @Column(name = "check_out_time", columnDefinition = "time(0)", nullable = false)
    private LocalTime checkOutTime;

    // Pasif otel satışta görünmez (silme yerine).
    @Column(name = "is_active", columnDefinition = "bit", nullable = false)
    private Boolean active;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected Hotel() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public String getCode() {
        return code;
    }

    public String getName() {
        return name;
    }

    public String getCity() {
        return city;
    }

    public String getAddress() {
        return address;
    }

    public String getPhone() {
        return phone;
    }

    public String getContactEmail() {
        return contactEmail;
    }

    public String getDescription() {
        return description;
    }

    public LocalTime getCheckInTime() {
        return checkInTime;
    }

    public LocalTime getCheckOutTime() {
        return checkOutTime;
    }

    public Boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
