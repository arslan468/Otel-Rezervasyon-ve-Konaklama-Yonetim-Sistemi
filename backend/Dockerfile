# =============================================================================
# backend/Dockerfile — Spring Boot backend'in Docker imajı
# =============================================================================
# NE YAPAR: Backend'i derleyip çalıştırılabilir bir konteyner imajı üretir.
#   docker compose (depo kökündeki docker-compose.yml) bu dosyayı "backend" servisi için kullanır.
# NEDEN İKİ AŞAMA (multi-stage build)?
#   1. aşama (build): JDK + Maven ile jar derlenir. JDK, Maven ve indirilen bağımlılıklar büyüktür.
#   2. aşama (run): sadece JRE + jar kopyalanır. Son imaj küçük olur (~200 MB yerine ~700 MB değil)
#      ve içinde derleyici/kaynak kod bulunmaz; saldırı yüzeyi azalır.
# BAĞLANTILAR: ayarlar ortam değişkenlerinden gelir (application.yml'deki ${DB_URL} vb.);
#   CI'daki "Docker imajı" işi bu dosyanın derlendiğini her PR'da doğrular.
# =============================================================================

# ---- 1. aşama: derleme ------------------------------------------------------
# eclipse-temurin: Adoptium'un resmi OpenJDK dağıtımı; CI'da da aynı dağıtım (temurin 21) kullanılıyor.
FROM eclipse-temurin:21-jdk AS build
WORKDIR /workspace

# Önce sadece Maven tanımları kopyalanır ve bağımlılıklar indirilir. Docker her satırı katman
# (layer) olarak önbelleğe alır: kaynak kod değişse de pom.xml değişmediyse bu uzun adım
# tekrar çalışmaz, derleme hızlanır.
COPY mvnw pom.xml ./
COPY .mvn .mvn
RUN chmod +x mvnw && ./mvnw -B -q dependency:go-offline

# Sonra kaynak kod kopyalanır ve jar üretilir. Testler CI'da zaten koşuyor; imajda tekrar
# koşmamak için -DskipTests (imaj derlemesi hızlı kalsın).
COPY src src
RUN ./mvnw -B -q package -DskipTests && cp target/*.jar app.jar

# ---- 2. aşama: çalıştırma ---------------------------------------------------
FROM eclipse-temurin:21-jre
WORKDIR /app

# Güvenlik: uygulama root olarak değil, yetkisiz "app" kullanıcısıyla çalışır. Konteynerden
# kaçış gibi bir açık olursa saldırganın yetkisi sınırlı kalır.
RUN groupadd --system app && useradd --system --gid app --home /app app \
    && mkdir -p /app/runtime/uploads && chown -R app:app /app
USER app

COPY --from=build --chown=app:app /workspace/app.jar app.jar

# Bilgi amaçlı: uygulama 8080'i dinler (application.yml server.port). Dışarı açma işini
# docker-compose'daki "ports" ve Cloudflare Tunnel yapar.
EXPOSE 8080

# Konteyner belleğinin %75'ini Java heap'e ver (konteyner sınırını aşıp öldürülmesin diye).
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75", "-jar", "/app/app.jar"]
