package com.anadoluhotels.entity;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import java.util.Map;
import java.util.TreeMap;

import org.hibernate.boot.Metadata;
import org.hibernate.boot.MetadataSources;
import org.hibernate.boot.registry.StandardServiceRegistry;
import org.hibernate.boot.registry.StandardServiceRegistryBuilder;
import org.hibernate.dialect.SQLServerDialect;
import org.hibernate.mapping.PersistentClass;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

/**
 * Entity eşlemelerinin veritabanı OLMADAN denetlenmesi (CI backend işi; SQL Server gerekmez).
 *
 * NE YAPAR? Hibernate'e 14 entity sınıfını verip eşleme modelini (metadata) kurar. Eşlemede hata
 * varsa (ör. olmayan sınıfa ilişki, iki alan aynı sütunda) bu adım istisna atar. Sonra:
 *   - her entity'nin dbo şemasında, beklenen tabloya bağlı olduğu,
 *   - hepsinin salt okunur (@Immutable -> isMutable()=false) olduğu denetlenir.
 * Gerçek şemayla karşılaştırma (sütun var mı, türü aynı mı) ise uygulama açılırken
 * ddl-auto=validate ile yapılır; CI'daki api işi bunu gerçek SQL Server'da kanıtlar.
 * BAĞLANTILAR: entity/package-info.java, application.yml (spring.jpa.hibernate.ddl-auto).
 */
class EntityMappingTest {

    // Entity -> tablo eşlemesi; ödev PDF'indeki 13 tablo + otel.
    private static final Map<Class<?>, String> EXPECTED = Map.ofEntries(
            Map.entry(Hotel.class, "hotels"), Map.entry(RoomType.class, "room_types"), Map.entry(Room.class, "rooms"),
            Map.entry(SeasonPrice.class, "season_prices"), Map.entry(Guest.class, "guests"),
            Map.entry(UserAccountEntity.class, "users"), Map.entry(Staff.class, "staff"),
            Map.entry(Reservation.class, "reservations"), Map.entry(Stay.class, "stays"),
            Map.entry(ExtraService.class, "extra_services"), Map.entry(StayService.class, "stay_services"),
            Map.entry(Payment.class, "payments"), Map.entry(CleaningTask.class, "cleaning_tasks"),
            Map.entry(AuditLog.class, "audit_logs"));

    // Veritabanına bağlanmadan çalışsın diye JDBC metadata erişimi kapalı, lehçe elle verildi.
    private final StandardServiceRegistry registry = new StandardServiceRegistryBuilder()
            .applySetting("hibernate.dialect", SQLServerDialect.class.getName())
            .applySetting("hibernate.boot.allow_jdbc_metadata_access", "false")
            .build();

    @AfterEach
    void close() {
        StandardServiceRegistryBuilder.destroy(registry);
    }

    @Test
    void allEntitiesMapToExpectedTablesAndAreReadOnly() {
        MetadataSources sources = new MetadataSources(registry);
        EXPECTED.keySet().forEach(sources::addAnnotatedClass);
        Metadata metadata = sources.buildMetadata();   // eşleme hatası varsa burada istisna

        Map<String, String> tables = new TreeMap<>();
        List<PersistentClass> bindings = List.copyOf(metadata.getEntityBindings());
        for (PersistentClass pc : bindings) {
            tables.put(pc.getClassName(), pc.getTable().getSchema() + "." + pc.getTable().getName());
            assertThat(pc.isMutable()).as(pc.getClassName() + " salt okunur olmalı").isFalse();
        }
        assertThat(bindings).hasSize(EXPECTED.size());
        EXPECTED.forEach((cls, table) -> assertThat(tables).containsEntry(cls.getName(), "dbo." + table));
    }
}
