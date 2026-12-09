package com.anadoluhotels.common;

/**
 * Veritabanındaki CHECK kısıtlarıyla BİREBİR aynı değerleri taşıyan enum'lar.
 *
 * NE YAPAR: Java tarafında durum/rol gibi alanları serbest String yerine sabit
 * değer kümesiyle temsil eder; yanlış yazılmış bir değer derleme anında yakalanır.
 *
 * NEDEN İKİ YERDE (DB + Java): Asıl güvence veritabanındaki CHECK kısıtıdır; uygulama
 * dışından (SSMS, seed, trigger) gelen yazmalar da o kısıta takılır. Enum ise
 * Java kodunun doğru değeri göndermesini sağlar. İki liste değişirse BİRLİKTE değişmelidir;
 * hoca "enum ile CHECK uyuşmazsa ne olur?" diye sorarsa: INSERT/UPDATE CHECK ihlaliyle
 * (Msg 547) reddedilir, API 500 yerine anlamlı hata dönecek şekilde 5. günde eşlenecek.
 *
 * Her enum'un karşılık geldiği kısıt aşağıda yazılıdır.
 */
public final class DomainEnums {

    // Yalnızca enum'ları gruplayan yardımcı sınıf; örneği oluşturulmasın diye private constructor.
    private DomainEnums() {
    }

    // users.role -> CK_users_role (V001). GUEST: misafir hesabı (guest_id dolu),
    // RECEPTION/ADMIN: personel hesabı (staff_id dolu) -> CK_users_owner kuralı.
    public enum Role { GUEST, RECEPTION, ADMIN }

    // reservations.status -> CK_reservations_status (V002). Yaşam döngüsü:
    // PENDING (ödeme bekliyor) -> CONFIRMED -> CHECKED_IN -> COMPLETED;
    // yan dallar: CANCELLED (iptal), EXPIRED (ödeme süresi doldu), NO_SHOW (gelmedi).
    public enum ReservationStatus { PENDING, CONFIRMED, CHECKED_IN, COMPLETED, CANCELLED, EXPIRED, NO_SHOW }

    // rooms.status -> CK_rooms_status (V001). Check-in'de OCCUPIED, check-out'ta CLEANING,
    // temizlik bitince AVAILABLE olur; MAINTENANCE odası satışa kapalıdır.
    public enum RoomStatus { AVAILABLE, OCCUPIED, CLEANING, MAINTENANCE }

    // cleaning_tasks.status -> CK_cleaning_tasks_status (V002). Bir odanın aynı anda tek açık
    // görevi olabilir (UX_cleaning_tasks_open_room filtreli unique index).
    public enum CleaningStatus { PENDING, IN_PROGRESS, DONE }

    // payments.entry_type -> CK_payments_entry_type (V002). REFUND satırı mutlaka bir CHARGE'a bağlanır.
    public enum PaymentEntryType { CHARGE, REFUND }

    // payment_operations.operation_type -> CK_payment_operations_type (V002).
    // UNIQUE(reservation_id, operation_type) sayesinde aynı işlem iki kez yapılamaz (idempotency).
    public enum PaymentOperationType { ROOM_PAYMENT, CHECKOUT, CANCELLATION }

    // guests.document_type -> CK_guests_document_type (V001): TC kimlik no veya pasaport.
    public enum DocumentType { NATIONAL_ID, PASSPORT }

    // staff.job_title -> CK_staff_job_title (V001). Seed'de her otele 2 resepsiyon, 3 kat görevlisi,
    // tüm zincir için 1 müdür eklenir (database/seed/001_catalog.sql).
    public enum JobTitle { RECEPTION, HOUSEKEEPING, MANAGER }

    // stay_services.status -> CK_stay_services_status (V002). Hatalı girilen ekstra hizmet
    // silinmez, VOID yapılır; böylece hesap geçmişi ve audit izi korunur.
    public enum ServiceStatus { ACTIVE, VOID }
}
