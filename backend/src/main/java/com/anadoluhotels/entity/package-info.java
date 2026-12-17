/**
 * ENTITY katmanı: veritabanı tablolarının Java modeli (ödevin "Entity, Repository, Service,
 * Controller" katmanlı mimari maddesi).
 *
 * <p>NE İŞE YARAR? Ödev PDF'indeki 13 tablonun (OdaTipi, Oda, SezonFiyati, Misafir, Kullanici,
 * Personel, Rezervasyon, Konaklama, EkHizmet, KonaklamaHizmeti, Odeme, TemizlikKaydi, IslemLog)
 * ve çoklu otel için eklenen otel tablosunun JPA karşılığıdır. Tablolar arası yabancı anahtarlar
 * burada {@code @ManyToOne} ilişkisi olarak görünür; ER diyagramının (docs/images/er-diagram.png)
 * koddaki aynasıdır.
 *
 * <p>NASIL DOĞRULANIR? application.yml'de {@code spring.jpa.hibernate.ddl-auto: validate}.
 * Uygulama açılırken Hibernate her entity'yi veritabanıyla karşılaştırır: tablo, sütun ve sütun
 * türü uymazsa uygulama HİÇ AÇILMAZ. Yani şema (migration dosyaları V001–V010) ile Java modeli
 * birbirinden kopamaz. CI'daki {@code api} işi backend'i gerçek SQL Server'a karşı başlattığı için
 * bu kontrol her PR'da yapılır. Tabloları Hibernate OLUŞTURMAZ; şemanın tek sahibi migration'lardır.
 *
 * <p>NEDEN @Immutable (salt okunur)? Bu projede yazma işlemleri iş kurallarını veritabanında
 * uygulayan stored procedure'ler (usp_create_reservation_hold, usp_check_out ...) ve trigger'lar
 * üzerinden yapılır; ödev de "yalnızca ORM ile tablo okumak yeterli değildir" diyor. Entity'den
 * doğrudan UPDATE yapılsaydı procedure'deki kontroller atlanabilirdi. @Immutable, Hibernate'in bu
 * nesnelerden hiçbir zaman UPDATE üretmemesini garanti eder. Procedure çağrıları
 * repository/ProcedureExecutor, okuma sorguları JdbcTemplate ile yapılır.
 *
 * <p>NEDEN columnDefinition? Yalnız doğrulama içindir: SQL Server'da Türkçe metinler nvarchar,
 * kodlar varchar, kişi sayısı tinyint, para decimal(12,2), zamanlar datetime2(3). Hibernate'in
 * varsayılan tahmini (ör. String -> varchar) bunlardan farklı olabilir; columnDefinition gerçek
 * türü söyler ve doğrulama birebir karşılaştırır.
 *
 * <p>row_version (rowversion) sütunları entity'de yok: iyimser kilit JDBC tarafında
 * ({@code WHERE id = ? AND row_version = ?}) uygulanıyor; JPA {@code @Version} kullanılmıyor.
 * Ara/yardımcı tablolar (reservation_nights, room_night_locks, payment_operations, email_outbox ...)
 * entity olarak modellenmedi; yalnız procedure'ler kullanır.
 */
package com.anadoluhotels.entity;
