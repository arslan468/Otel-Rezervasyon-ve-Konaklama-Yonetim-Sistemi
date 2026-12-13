package com.anadoluhotels.repository;

import static org.assertj.core.api.Assertions.assertThat;

import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDateTime;
import java.util.TimeZone;

import org.junit.jupiter.api.Test;

import com.anadoluhotels.repository.ReservationQueryRepository.Scope;

/**
 * ReservationQueryRepository'nin veritabanı gerektirmeyen yardımcılarının testi.
 *
 * NE TEST EDER:
 *   - Aktif/geçmiş filtresi: 7 durumun HEPSİ tam olarak bir gruba düşer (CK_reservations_status ile
 *     aynı küme); "ALL" filtre eklemez.
 *   - datetime2 -> Instant çevirisi JVM saat diliminden etkilenmez (sunucu İstanbul saatinde de
 *     çalışsa 07:30 UTC değeri 07:30Z kalır).
 *   - rowversion onaltılık metne çevrilir.
 * Asıl SQL sorguları CI'daki veritabanı testlerinde (database/tests) aynı tablolarla doğrulanıyor.
 * BAĞLANTILAR: ReservationQueryRepository, V002 CK_reservations_status.
 */
class ReservationQueryRepositoryTest {

    @Test
    void everyStatusFallsIntoExactlyOneScope() {
        String active = ReservationQueryRepository.scopeFilter(Scope.ACTIVE);
        String past = ReservationQueryRepository.scopeFilter(Scope.PAST);
        for (String s : new String[] {"PENDING", "CONFIRMED", "CHECKED_IN", "COMPLETED", "CANCELLED", "EXPIRED", "NO_SHOW"}) {
            boolean inActive = active.contains("'" + s + "'");
            boolean inPast = past.contains("'" + s + "'");
            assertThat(inActive ^ inPast).as(s).isTrue();
        }
        assertThat(ReservationQueryRepository.scopeFilter(Scope.ALL)).isEmpty();
    }

    @Test
    void utcConversionIgnoresJvmTimeZone() {
        TimeZone original = TimeZone.getDefault();
        try {
            TimeZone.setDefault(TimeZone.getTimeZone("Europe/Istanbul"));
            Timestamp ts = Timestamp.valueOf(LocalDateTime.of(2026, 12, 12, 7, 30));
            assertThat(ReservationQueryRepository.utc(ts)).isEqualTo(Instant.parse("2026-12-12T07:30:00Z"));
            assertThat(ReservationQueryRepository.utc(null)).isNull();
        } finally {
            TimeZone.setDefault(original);
        }
    }

    @Test
    void rowVersionIsHex() {
        assertThat(ReservationQueryRepository.version(new byte[] {0, 0, 0, 0, 0, 0, 0x07, (byte) 0xD1}))
                .isEqualTo("00000000000007D1");
    }

    /** Resepsiyon araması: filtreler yalnızca verildiğinde eklenir, LIKE özel karakterleri kaçışlanır. */
    @Test
    void hotelSearchBuildsOnlyGivenFilters() {
        java.util.List<Object> args = new java.util.ArrayList<>();
        assertThat(ReservationQueryRepository.hotelSearchWhere(
                new ReservationQueryRepository.HotelSearch(1, null, null, null, null), args))
                .isEqualTo("WHERE rt.hotel_id = ? ");
        assertThat(args).containsExactly(1);

        args.clear();
        String w = ReservationQueryRepository.hotelSearchWhere(new ReservationQueryRepository.HotelSearch(2, " ah-1%_ ",
                com.anadoluhotels.common.DomainEnums.ReservationStatus.CONFIRMED,
                java.time.LocalDate.of(2026, 12, 1), java.time.LocalDate.of(2026, 12, 31)), args);
        assertThat(w).contains("LIKE ?").contains("r.status = ?").contains(">= ?").contains("<= ?");
        assertThat(args.get(1)).isEqualTo("ah-1[%][_]%");   // kullanıcının % ve _ karakterleri düz metin
        assertThat(args.get(2)).isEqualTo("CONFIRMED");
        assertThat(args).hasSize(5);
    }
}
