package com.anadoluhotels.dto;

import java.time.LocalDate;
import java.util.List;

import com.anadoluhotels.common.DomainEnums.DocumentType;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Past;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * Konaklayan kişi listesi (PUT /reservations/{id}/occupants) istek kayıtları (sözleşme 9.3).
 *
 * GuestRequest alanları dbo.guests sütunlarıyla birebir; sınırlar sütun uzunluklarıyla aynı
 * (ad 80, belge no 30, telefon 25, e-posta 254). Kimlik belgesi (tip + ülke + numara) bir kişiyi
 * tekil tanımlar: UQ_guests_document (V001). Aynı belgeyle gelen kişi YENİ kayıt açılmadan
 * mevcut misafir kaydına bağlanır.
 * Yanıt: güncel ReservationResponse (occupants dolu).
 * BAĞLANTILAR: OccupantController, OccupantService, V001 guests, V002 reservation_guests.
 */
public final class OccupantDtos {

    private OccupantDtos() {
    }

    public record GuestRequest(
            @NotBlank @Size(max = 80) String firstName,
            @NotBlank @Size(max = 80) String lastName,
            @NotNull DocumentType documentType,
            @NotBlank @Pattern(regexp = "[A-Za-z]{2}", message = "İki harfli ülke kodu olmalı (ör. TR)") String documentCountry,
            @NotBlank @Size(max = 30) String documentNumber,
            @NotNull @Past LocalDate birthDate,
            @Size(max = 25) String phone,
            @Email @Size(max = 254) String email) {
    }

    /** Listenin TAMAMI gönderilir, eskisinin yerine geçer. Sıra = position (1'den başlar). */
    public record OccupantsRequest(@NotEmpty @Size(max = 10) List<@Valid GuestRequest> occupants) {
    }
}
