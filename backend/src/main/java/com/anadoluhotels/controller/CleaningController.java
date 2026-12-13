package com.anadoluhotels.controller;

import java.util.List;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.anadoluhotels.common.DomainEnums.CleaningStatus;
import com.anadoluhotels.dto.CleaningDtos.CleaningTaskResponse;
import com.anadoluhotels.dto.CleaningDtos.CompleteCleaningRequest;
import com.anadoluhotels.dto.CleaningDtos.HousekeeperResponse;
import com.anadoluhotels.dto.CleaningDtos.StartCleaningRequest;
import com.anadoluhotels.security.CurrentUserService;
import com.anadoluhotels.service.CleaningService;

import jakarta.validation.Valid;

/**
 * Temizlik işleri uçları (/api/v1/reception altında: yalnız RECEPTION ve ADMIN).
 *
 *   GET  /reception/cleaning-tasks?hotelId=&status=      : açık işler (status yoksa) veya duruma göre
 *   GET  /reception/housekeepers?hotelId=                : atanabilecek kat görevlileri
 *   POST /reception/cleaning-tasks/{id}/start            : {assignedStaffId, version} PENDING -> IN_PROGRESS
 *   POST /reception/cleaning-tasks/{id}/complete         : {version, notes?} IN_PROGRESS -> DONE (oda AVAILABLE)
 *
 * NEDEN iş OLUŞTURMA ucu yok? Temizlik işini check-out trigger'ı açar (V007); elle açılırsa
 * aynı oda için ikinci açık iş UX_cleaning_tasks_open_room filtreli unique indeksine takılırdı.
 * BAĞLANTILAR: CleaningService, SecurityConfig, CleaningControllerTest.
 */
@RestController
@RequestMapping("/api/v1/reception")
public class CleaningController {

    private final CleaningService cleaning;
    private final CurrentUserService currentUser;

    public CleaningController(CleaningService cleaning, CurrentUserService currentUser) {
        this.cleaning = cleaning;
        this.currentUser = currentUser;
    }

    @GetMapping("/cleaning-tasks")
    public List<CleaningTaskResponse> list(@RequestParam(required = false) Integer hotelId,
                                           @RequestParam(required = false) CleaningStatus status) {
        return cleaning.list(currentUser.require(), hotelId, status);
    }

    @GetMapping("/housekeepers")
    public List<HousekeeperResponse> housekeepers(@RequestParam(required = false) Integer hotelId) {
        return cleaning.housekeepers(currentUser.require(), hotelId);
    }

    @PostMapping("/cleaning-tasks/{id}/start")
    public CleaningTaskResponse start(@PathVariable int id, @Valid @RequestBody StartCleaningRequest request) {
        return cleaning.start(currentUser.require(), id, request.assignedStaffId(), request.version());
    }

    @PostMapping("/cleaning-tasks/{id}/complete")
    public CleaningTaskResponse complete(@PathVariable int id, @Valid @RequestBody CompleteCleaningRequest request) {
        return cleaning.complete(currentUser.require(), id, request.version(), request.notes());
    }
}
