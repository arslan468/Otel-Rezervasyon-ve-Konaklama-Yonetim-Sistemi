package com.anadoluhotels.common;

import java.util.List;

import org.springframework.data.domain.Page;

/**
 * Sayfalı liste yanıtı: {"items": [], "page": 0, "size": 20, "totalElements": 0}.
 *
 * NE YAPAR: Spring Data'nın Page nesnesini sadece frontend'in ihtiyaç duyduğu 4 alana indirger.
 *
 * NEDEN: Page'i doğrudan JSON'a çevirmek Spring'in iç alanlarını (pageable, sort, ...) dışarı açar
 * ve sürüm değişince yanıt biçimi değişebilir. Kendi kaydımız sabit bir sözleşme sağlar
 * (docs/project-contract.md). Rezervasyon listesi, oda listesi, audit log ekranı bunu kullanacak.
 *
 * "record": Java 16+ değişmez veri sınıfı; constructor, getter, equals/hashCode otomatik üretilir.
 */
public record PageResponse<T>(List<T> items, int page, int size, long totalElements) {

    // Fabrika metodu: repository'den dönen Page<T>'yi PageResponse<T>'ye çevirir.
    // page.getNumber() 0 tabanlıdır (ilk sayfa 0).
    public static <T> PageResponse<T> from(Page<T> page) {
        return new PageResponse<>(page.getContent(), page.getNumber(), page.getSize(), page.getTotalElements());
    }
}
