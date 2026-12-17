package com.anadoluhotels.entity;

import java.time.Instant;
import java.time.LocalDate;

import org.hibernate.annotations.Immutable;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * ENTITY: dbo.guests tablosu. Ödev PDF'indeki karşılığı: Misafir.
 *
 * Misafir kimlik bilgisi. Belge (tür + ülke + numara) benzersizdir (UQ_guests_document); e-posta
 * giriş hesabında (users) tutulur, burada isteğe bağlı iletişim alanıdır.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "guests")
public class Guest {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Ad.
    @Column(name = "first_name", columnDefinition = "nvarchar(80)", nullable = false)
    private String firstName;

    // Soyad.
    @Column(name = "last_name", columnDefinition = "nvarchar(80)", nullable = false)
    private String lastName;

    // NATIONAL_ID (TC) veya PASSPORT.
    @Column(name = "document_type", columnDefinition = "varchar(15)", nullable = false)
    private String documentType;

    // Belgeyi veren ülke (ISO, ör. TR).
    @Column(name = "document_country", columnDefinition = "char(2)", nullable = false)
    private String documentCountry;

    // TC kimlik veya pasaport numarası.
    @Column(name = "document_number", columnDefinition = "nvarchar(30)", nullable = false)
    private String documentNumber;

    // Doğum tarihi.
    @Column(name = "birth_date", columnDefinition = "date", nullable = false)
    private LocalDate birthDate;

    // Telefon.
    @Column(name = "phone", columnDefinition = "nvarchar(25)")
    private String phone;

    // İletişim e-postası.
    @Column(name = "email", columnDefinition = "nvarchar(254)")
    private String email;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected Guest() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public String getFirstName() {
        return firstName;
    }

    public String getLastName() {
        return lastName;
    }

    public String getDocumentType() {
        return documentType;
    }

    public String getDocumentCountry() {
        return documentCountry;
    }

    public String getDocumentNumber() {
        return documentNumber;
    }

    public LocalDate getBirthDate() {
        return birthDate;
    }

    public String getPhone() {
        return phone;
    }

    public String getEmail() {
        return email;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
