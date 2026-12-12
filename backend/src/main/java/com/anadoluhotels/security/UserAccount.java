package com.anadoluhotels.security;

import com.anadoluhotels.common.DomainEnums.Role;

/**
 * Giriş yapan (veya yapmaya çalışan) kullanıcının veritabanındaki görünümü.
 *
 * NE TAŞIR: dbo.users satırı + bağlı olduğu personel (dbo.staff) ya da misafir (dbo.guests) bilgisi.
 *   - guestId : GUEST rolünde dolu (users.guest_id)
 *   - staffId : RECEPTION/ADMIN rolünde dolu (users.staff_id)
 *   - hotelId : personelin oteli (staff.hotel_id). Genel müdürde (MANAGER) NULL = tüm oteller.
 *   - active  : users.is_active VE (personelse) staff.is_active. İkisinden biri kapalıysa giriş yok.
 *   - displayName: ekranda "Hoş geldin, ..." için ad soyad.
 *
 * NEDEN record ve JPA entity değil? Bu nesne yalnızca okunur; tek sorguyla (UserAccountRepository)
 * doldurulur. Entity kullanmak gereksiz yere oturum/önbellek ve ilişki yönetimi getirirdi.
 * passwordHash DIŞARI ASLA DÖNMEZ: API yanıtı için UserSummary (dto) kullanılır.
 *
 * BAĞLANTILAR: UserAccountRepository (doldurur), AuthService (parola kontrolü),
 * JwtTokenService (claim'ler), CurrentUserService (her istekte aktiflik kontrolü).
 */
public record UserAccount(
        Integer id,
        String email,
        String passwordHash,
        Role role,
        boolean active,
        Integer guestId,
        Integer staffId,
        Integer hotelId,
        String displayName) {
}
