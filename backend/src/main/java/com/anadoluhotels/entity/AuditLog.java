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
 * ENTITY: dbo.audit_logs tablosu. Ödev PDF'indeki karşılığı: IslemLog.
 *
 * İşlem geçmişi. Yalnız trigger'lar yazar (tr_reservations_audit, tr_payments_audit); uygulamanın
 * bu tabloya yazma yolu yoktur. Yönetici 'İşlem geçmişi' ekranında okunur.
 *
 * Ortak kurallar için package-info.java'ya bakın: @Immutable (yazma procedure/JDBC ile),
 * columnDefinition yalnız açılıştaki şema doğrulaması (ddl-auto=validate) içindir.
 */
@Entity
@Immutable
@Table(schema = "dbo", name = "audit_logs")
public class AuditLog {

    // Birincil anahtar: SQL Server IDENTITY(1,1); değeri veritabanı üretir.
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Integer id;

    // Değişen tablo (reservations / payments).
    @Column(name = "table_name", columnDefinition = "varchar(50)", nullable = false)
    private String tableName;

    // Değişen kaydın id'si.
    @Column(name = "record_id", columnDefinition = "int", nullable = false)
    private Integer recordId;

    // INSERT / UPDATE / DELETE.
    @Column(name = "action", columnDefinition = "varchar(10)", nullable = false)
    private String action;

    // Önceki değerler (JSON).
    @Column(name = "old_values", columnDefinition = "nvarchar(max)")
    private String oldValues;

    // Yeni değerler (JSON).
    @Column(name = "new_values", columnDefinition = "nvarchar(max)")
    private String newValues;

    // İşlemi yapan hesap (SESSION_CONTEXT'ten); sistem işinde boş.
    @ManyToOne(fetch = FetchType.LAZY)   // LAZY: ilişkili kayıt yalnız erişilince okunur
    @JoinColumn(name = "actor_user_id")
    private UserAccountEntity actor;

    // API / JOB / DATABASE: değişikliğin kaynağı.
    @Column(name = "source", columnDefinition = "varchar(20)", nullable = false)
    private String source;

    // Değişiklik zamanı (UTC).
    @Column(name = "occurred_at", columnDefinition = "datetime2(3)", nullable = false)
    private Instant occurredAt;

    // JPA'nın nesneyi oluşturabilmesi için parametresiz kurucu (dışarıdan kullanılmaz).
    protected AuditLog() {
    }

    // Yalnız okuma metotları: setter yok, çünkü entity değiştirilmez (@Immutable).
    public Integer getId() {
        return id;
    }

    public String getTableName() {
        return tableName;
    }

    public Integer getRecordId() {
        return recordId;
    }

    public String getAction() {
        return action;
    }

    public String getOldValues() {
        return oldValues;
    }

    public String getNewValues() {
        return newValues;
    }

    public UserAccountEntity getActor() {
        return actor;
    }

    public String getSource() {
        return source;
    }

    public Instant getOccurredAt() {
        return occurredAt;
    }
}
