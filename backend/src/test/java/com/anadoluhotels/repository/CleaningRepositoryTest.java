package com.anadoluhotels.repository;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

/**
 * CleaningRepository.parseVersion testi: istemciden gelen sürüm metni rowversion baytlarına çevrilir;
 * biçimsiz metin hata (500) değil "eşleşmeyen sürüm" (boş dizi) olur ve servis 409 döner.
 * BAĞLANTILAR: CleaningRepository, ReservationQueryRepository.version (ters yön).
 */
class CleaningRepositoryTest {

    @Test
    void versionRoundTrip() {
        byte[] bytes = CleaningRepository.parseVersion("00000000000007D1");
        assertThat(bytes).hasSize(8);
        assertThat(ReservationQueryRepository.version(bytes)).isEqualTo("00000000000007D1");
        assertThat(CleaningRepository.parseVersion("07d1")).containsExactly(0x07, 0xD1);
        assertThat(CleaningRepository.parseVersion("zz")).isEmpty();
        assertThat(CleaningRepository.parseVersion("abc")).isEmpty();   // tek sayıda karakter
    }
}
