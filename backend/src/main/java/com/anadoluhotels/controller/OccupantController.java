package com.anadoluhotels.controller;

import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.dto.OccupantDtos.OccupantsRequest;
import com.anadoluhotels.dto.ReservationDtos.ReservationResponse;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.OccupantService;

import jakarta.validation.Valid;

/**
 * PUT /api/v1/reservations/{id}/occupants : konaklayan kişi listesini TAMAMEN değiştirir.
 *
 * NEDEN PUT? Gönderilen liste kaynağın yeni hâlidir (tam değiştirme); aynı istek tekrar gelirse
 * sonuç değişmez (idempotent). Tek kişi eklemek için de tam liste gönderilir.
 * Kim kullanır? Misafir ödeme ekranından önce, resepsiyon check-in sırasında (kimlik kontrolü).
 * BAĞLANTILAR: OccupantService, ReservationController (aynı /reservations altı), OccupantControllerTest.
 */
@RestController
public class OccupantController {

    private final OccupantService occupants;
    private final CurrentUserService currentUser;

    public OccupantController(OccupantService occupants, CurrentUserService currentUser) {
        this.occupants = occupants;
        this.currentUser = currentUser;
    }

    @PutMapping("/api/v1/reservations/{id}/occupants")
    public ReservationResponse replace(@PathVariable int id, @Valid @RequestBody OccupantsRequest request) {
        return occupants.replace(currentUser.require(), id, request.occupants());
    }
}
