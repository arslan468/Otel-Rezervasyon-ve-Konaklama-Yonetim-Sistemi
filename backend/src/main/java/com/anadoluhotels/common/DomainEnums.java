package com.anadoluhotels.common;

/**
 * Veritabanındaki CHECK kısıtlarıyla birebir aynı değerleri taşıyan enum'lar.
 */
public final class DomainEnums {

    private DomainEnums() {
    }

    public enum Role { GUEST, RECEPTION, ADMIN }

    public enum ReservationStatus { PENDING, CONFIRMED, CHECKED_IN, COMPLETED, CANCELLED, EXPIRED, NO_SHOW }

    public enum RoomStatus { AVAILABLE, OCCUPIED, CLEANING, MAINTENANCE }

    public enum CleaningStatus { PENDING, IN_PROGRESS, DONE }

    public enum PaymentEntryType { CHARGE, REFUND }

    public enum PaymentOperationType { ROOM_PAYMENT, CHECKOUT, CANCELLATION }

    public enum DocumentType { NATIONAL_ID, PASSPORT }

    public enum JobTitle { RECEPTION, HOUSEKEEPING, MANAGER }

    public enum ServiceStatus { ACTIVE, VOID }
}
