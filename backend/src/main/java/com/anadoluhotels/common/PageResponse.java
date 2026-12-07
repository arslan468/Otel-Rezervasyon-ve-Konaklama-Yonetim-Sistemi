package com.anadoluhotels.common;

import java.util.List;

import org.springframework.data.domain.Page;

/**
 * Sayfalı liste yanıtı: {"items": [], "page": 0, "size": 20, "totalElements": 0}.
 */
public record PageResponse<T>(List<T> items, int page, int size, long totalElements) {

    public static <T> PageResponse<T> from(Page<T> page) {
        return new PageResponse<>(page.getContent(), page.getNumber(), page.getSize(), page.getTotalElements());
    }
}
