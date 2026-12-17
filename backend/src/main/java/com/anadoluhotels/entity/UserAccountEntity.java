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
 * ENTITY: dbo.users tablosu. Ödev PDF'indeki karşılığı: Kullanici.
 *
 * Giriş hesabı. Rol GUEST ise misafire, RECEPTION/ADMIN ise personele bağlıdır
 * (CK_users_role_link). Parola yalnız BCrypt özeti olarak saklanır. (Adı UserAccountEntity:
 * security.UserAccount oturumdaki kullanıcıyı taşıyan ayrı bir kayıttır.)
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "users")
public class UserAccountEntity {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Giriş e-postası; UQ_users_email.
    @Column(name = "email", columnDefinition = "nvarchar(254)", nullable = false)
    private String email;

    // BCrypt özeti; düz parola hiçbir yerde yok.
    @Column(name = "password_hash", columnDefinition = "varchar(255)", nullable = false)
    private String passwordHash;

    // GUEST (misafir), RECEPTION (resepsiyon), ADMIN (yönetici).
    @Column(name = "role", columnDefinition = "varchar(20)", nullable = false)
    private String role;

    // Misafir hesabıysa ilgili misafir.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "guest_id")
    private Guest guest;

    // Personel hesabıysa ilgili personel.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "staff_id")
    private Staff staff;

    // Pasif hesap giriş yapamaz.
    @Column(name = "is_active", columnDefinition = "bit", nullable = false)
    private Boolean active;

    // Kayıt zamanı (UTC).
    @Column(name = "created_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant createdAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected UserAccountEntity() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public String getEmail() {
        return email;
    }

    public String getPasswordHash() {
        return passwordHash;
    }

    public String getRole() {
        return role;
    }

    public Guest getGuest() {
        return guest;
    }

    public Staff getStaff() {
        return staff;
    }

    public Boolean isActive() {
        return active;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }
}
