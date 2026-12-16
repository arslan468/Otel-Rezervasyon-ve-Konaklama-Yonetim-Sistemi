#!/usr/bin/env python3
"""
================================================================================
 migrate.py — Anadolu Hotels veritabanı kurulum ve test aracı
================================================================================
NE İŞE YARAR?
  Boş bir SQL Server'dan başlayıp projenin bütün veritabanını SIRAYLA ve TEKRARLANABİLİR
  şekilde kurar, ardından SQL testlerini çalıştırır. Hem geliştiricinin bilgisayarında
  hem de GitHub Actions CI'ında aynı komut kullanılır; böylece "bende çalışıyordu"
  sorunu yaşanmaz.

KOMUTLAR
  python3 scripts/migrate.py bootstrap   # veritabanını ve schema_migrations tablosunu oluşturur
  python3 scripts/migrate.py migrate     # database/migrations/V*.sql dosyalarını sırayla, BİR KEZ uygular
  python3 scripts/migrate.py seed        # database/seed/*.sql örnek verisini yükler
  python3 scripts/migrate.py test        # database/tests/*.sql testlerini koşar (biri bile düşerse çıkış kodu 1)
  python3 scripts/migrate.py all         # yukarıdakilerin hepsi, bu sırayla
  python3 scripts/migrate.py benchmark   # database/benchmark/*.sql: indeks önce/sonra ölçümü (8. gün)
                                         # (ayrı AnadoluHotelsBenchmark veritabanında; "all"a dahil değil,
                                         #  çünkü 60.000 satır üretir ve geliştirme kurulumunda gerekmez)
  python3 scripts/migrate.py app-user    # az yetkili uygulama kullanıcısı otel_app'i oluşturur/şifresini
                                         # günceller (DB_PASSWORD ortam değişkeninden; 17. gün)
  python3 scripts/migrate.py bundle      # tek dosyalık kurulum betiği üretir (veritabanına BAĞLANMAZ):
                                         # database/anadolu_hotels_tam_kurulum.sql (17. gün; teslim çıktısı)
  python3 scripts/migrate.py backup      # veritabanının tam yedeğini SQL Server'ın yedek klasörüne alır
                                         # (AnadoluHotels_YYYYMMDD_HHMMSS.bak, konteynerde /var/opt/mssql/data/; 17. gün)

NEDEN "MIGRATION" YAKLAŞIMI?
  Veritabanı şeması projede adım adım büyüyor (V001 katalog, V002 işlem tabloları,
  V003 trigger'lar...). Her adım numaralı ayrı bir dosyadır. Hangi dosyanın uygulandığı
  dbo.schema_migrations tablosunda tutulur; migrate komutu yalnızca henüz uygulanmamış
  dosyaları çalıştırır. Bu sayede komutu iki kez çalıştırmak veriyi bozmaz (idempotent);
  CI bunu her PR'da iki kez çalıştırarak kanıtlar.

NEDEN SADECE STANDART KÜTÜPHANE + sqlcmd?
  Ek Python paketi (pyodbc vb.) kurulumu her makinede sorun çıkarabilir. sqlcmd, SQL Server
  ile birlikte gelen resmi komut satırı istemcisidir ve "GO" ile ayrılmış betikleri (trigger,
  prosedür) doğru çalıştırır.

BAĞLANTI BİLGİSİ (ortam değişkenleri; şifre komut satırına/koda yazılmaz)
  MSSQL_SERVER   sunucu ve port     (varsayılan "localhost,1433")
  MSSQL_USER     kullanıcı           (varsayılan "sa")
  MSSQL_PASSWORD şifre               (zorunlu; sqlcmd'ye SQLCMDPASSWORD ile aktarılır)
  MSSQL_DB       veritabanı adı      (varsayılan "AnadoluHotels")
  SQLCMD         sqlcmd komutu       (varsayılan "sqlcmd")
                 Docker içindeki sqlcmd için örnek:
                 "docker exec -i -e SQLCMDPASSWORD otel_mssql /opt/mssql-tools18/bin/sqlcmd"
                 (CI tam olarak bunu kullanır: .github/workflows/ci.yml, "database" işi)

BAĞLANTILI DOSYALAR
  database/bootstrap.sql         -> bootstrap komutu
  database/migrations/V*.sql     -> migrate komutu
  database/seed/*.sql            -> seed komutu
  database/tests/*.sql           -> test komutu
  database/benchmark/*.sql       -> benchmark komutu (sonuçların yorumu: docs/index-benchmark.md)
  .github/workflows/ci.yml       -> her PR'da bootstrap, migrate (x2), seed, test
================================================================================
"""
from __future__ import annotations  # "str | None" gibi tip ipuçlarını eski Python'larda da kullanabilmek için

import os          # ortam değişkenlerini okumak için
import re          # migration dosya adını (V001__ad.sql) doğrulamak için
import shlex       # SQLCMD değişkenindeki komutu ("docker exec ...") güvenle parçalara ayırmak için
import subprocess  # sqlcmd'yi ayrı bir süreç olarak çalıştırmak için
import sys         # çıkış kodu ve komut satırı argümanları için
from pathlib import Path

# Depo kök klasörü: bu dosya scripts/ altında olduğu için iki üst klasör.
ROOT = Path(__file__).resolve().parent.parent
DB_DIR = ROOT / "database"

# Geçerli migration adı: "V" + 3 haneli numara + "__" + küçük harfli açıklama + ".sql"
# Örnek: V002__transactions.sql  -> sürüm "V002"
# Numaranın 3 hane olması dosyaların alfabetik sıralamada doğru sırada gelmesini sağlar.
VERSION_RE = re.compile(r"^(V\d{3})__([a-z0-9_]+)\.sql$")


def env(name: str, default: str | None = None) -> str:
    """Ortam değişkenini okur; yoksa ve varsayılanı da yoksa anlaşılır bir hatayla durur."""
    value = os.environ.get(name, default)
    if value is None or value == "":
        sys.exit(f"HATA: {name} ortam değişkeni tanımlı değil")
    return value


def sqlcmd(script: str, database: str, variables: dict[str, str] | None = None) -> str:
    """
    Verilen SQL betiğini sqlcmd ile çalıştırır ve çıktısını döndürür.

    Betik dosya yolu olarak değil STANDART GİRİŞ (stdin) üzerinden verilir. Nedeni:
    CI'da sqlcmd Docker konteynerinin içinde çalışıyor ve depodaki dosyaları göremiyor;
    stdin ise "docker exec -i" ile konteynere aktarılabiliyor.

    Hata olursa (sqlcmd sıfırdan farklı kodla çıkarsa) çıktıyı ekrana basar ve
    RuntimeError fırlatır; çağıran fonksiyon bunu yakalayıp "KALDI" yazar.
    """
    cmd = shlex.split(os.environ.get("SQLCMD", "sqlcmd")) + [
        "-S", env("MSSQL_SERVER", "localhost,1433"),  # sunucu,port
        "-U", env("MSSQL_USER", "sa"),                # SQL kimlik doğrulaması kullanıcısı
        "-d", database,                               # bağlanılacak veritabanı
        "-b",          # SQL hatası olursa sqlcmd hata koduyla çıksın (yoksa hata yutulur!)
        "-C",          # sunucunun kendinden imzalı sertifikasına güven (yerel/CI ortamı)
        "-I",          # QUOTED_IDENTIFIER ON: filtered index ve bazı özellikler bunu ister
        "-h", "-1",    # sütun başlığı satırı basma (çıktıyı programla okumak kolaylaşsın)
        "-W",          # sondaki boşlukları kırp
        "-f", "65001", # giriş/çıkış kodlaması UTF-8: Türkçe karakterler bozulmasın
    ]
    # sqlcmd değişkenleri: betik içinde $(DbName) gibi yerlere yazılır (bootstrap.sql).
    for key, value in (variables or {}).items():
        cmd += ["-v", f"{key}={value}"]
    proc = subprocess.run(
        cmd,
        input=script.encode("utf-8"),
        capture_output=True,
        # Şifre komut satırında görünmesin diye ortam değişkeniyle verilir
        # (komut satırı, makinedeki diğer süreçlerce "ps" ile görülebilir).
        env={**os.environ, "SQLCMDPASSWORD": env("MSSQL_PASSWORD")},
    )
    out = proc.stdout.decode("utf-8", "replace") + proc.stderr.decode("utf-8", "replace")
    if proc.returncode != 0:
        print(out)
        raise RuntimeError(f"sqlcmd çıkış kodu {proc.returncode}")
    return out


def bootstrap() -> None:
    """database/bootstrap.sql'i master veritabanında çalıştırır (hedef DB henüz olmayabilir)."""
    db = env("MSSQL_DB", "AnadoluHotels")
    script = (DB_DIR / "bootstrap.sql").read_text(encoding="utf-8")
    print(sqlcmd(script, "master", {"DbName": db}).strip())


def applied_versions(db: str) -> set[str]:
    """schema_migrations tablosundan daha önce uygulanmış sürümleri (V001, V002...) okur."""
    out = sqlcmd("SET NOCOUNT ON; SELECT version FROM dbo.schema_migrations;\nGO\n", db)
    return {line.strip() for line in out.splitlines() if line.strip()}


def wrap_in_transaction(body: str, version: str, file_name: str) -> str:
    """
    Bir migration dosyasını tek bir TRANSACTION içine sarar.

    Sonuç betik:
        SET XACT_ABORT ON;      -- herhangi bir hata transaction'ı otomatik geri alsın
        BEGIN TRANSACTION;
        GO
        <migration dosyasının içeriği, kendi GO'larıyla>
        GO
        INSERT INTO dbo.schema_migrations ...   -- "bu sürüm uygulandı" kaydı
        COMMIT TRANSACTION;

    Böylece migration yarıda kalırsa (ör. 5. tabloda hata) önceki 4 tablo da geri alınır
    ve schema_migrations'a kayıt düşmez; düzeltip tekrar çalıştırmak güvenlidir.
    GO bir SQL komutu değil, sqlcmd'nin "buraya kadarını gönder" işaretidir; CREATE TRIGGER
    ve CREATE PROCEDURE kendi batch'lerinin ilk komutu olmak zorunda olduğu için gereklidir.
    """
    safe_name = file_name.replace("'", "''")  # SQL string içinde tek tırnağı kaçır
    return (
        "SET XACT_ABORT ON;\nBEGIN TRANSACTION;\nGO\n"
        f"{body.rstrip()}\nGO\n"
        f"INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('{version}', N'{safe_name}');\n"
        "COMMIT TRANSACTION;\nGO\n"
    )


def migrate() -> None:
    """Henüz uygulanmamış V*.sql dosyalarını numara sırasıyla uygular."""
    db = env("MSSQL_DB", "AnadoluHotels")
    done = applied_versions(db)
    files = sorted((DB_DIR / "migrations").glob("V*.sql"))  # V001, V002, ... sırası
    seen: set[str] = set()
    for path in files:
        match = VERSION_RE.match(path.name)
        if not match:
            # Yanlış adlandırılmış dosya sessizce atlanmaz; hata verilir.
            sys.exit(f"HATA: geçersiz migration adı {path.name} (beklenen V001__ad.sql)")
        version = match.group(1)
        if version in seen:
            # İki kişi aynı gün aynı numarayı kullanırsa erkenden yakalanır.
            sys.exit(f"HATA: {version} numarası iki kez kullanılmış")
        seen.add(version)
        if version in done:
            print(f"atlandı  {path.name}")   # daha önce uygulanmış: tekrar çalıştırılmaz
            continue
        sqlcmd(wrap_in_transaction(path.read_text(encoding="utf-8"), version, path.name), db)
        print(f"uygulandı {path.name}")


def app_user() -> None:
    """
    Backend'in bağlandığı az yetkili kullanıcıyı (otel_app) kurar. Tekrar çalıştırmak güvenlidir.

    NEDEN? En az yetki ilkesi: backend "sa" ile bağlanırsa bir SQL injection açığı tüm sunucuyu
    (tablo silme, başka veritabanları) tehlikeye atar. otel_app yalnızca:
      - db_datareader / db_datawriter : tablolarda SELECT / INSERT / UPDATE / DELETE,
      - GRANT EXECUTE                 : stored procedure ve fonksiyonları çalıştırma
    yetkisine sahiptir. Tablo oluşturamaz, şema değiştiremez, başka veritabanını göremez.
    Trigger'lar ve procedure'ler tabloların sahibi (dbo) adına çalışır ("ownership chaining"),
    bu yüzden audit_logs gibi tablolara trigger üzerinden yazmak için ek yetki gerekmez.

    Şifre DB_PASSWORD ortam değişkeninden okunur (docker-compose'un backend'e verdiği değerin
    aynısı). Komut satırına yazılmaz; betik sqlcmd'ye stdin ile gider. Tek tırnak '' ile kaçırılır.
    Login zaten varsa yalnızca şifresi güncellenir (ALTER LOGIN), yoksa oluşturulur.
    BAĞLANTI: docs/deploy.md adım 4 (eskiden elle çalıştırılan komutun yerini aldı), CI "api" işi
    (backend'i bu kullanıcıyla başlatıp Postman senaryolarını koşar; yetkinin yettiğinin kanıtı).
    """
    db = env("MSSQL_DB", "AnadoluHotels")
    password = env("DB_PASSWORD").replace("'", "''")
    login = "otel_app"
    script = f"""
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'{login}')
    CREATE LOGIN [{login}] WITH PASSWORD = N'{password}', CHECK_POLICY = ON, DEFAULT_DATABASE = [{db}];
ELSE
    ALTER LOGIN [{login}] WITH PASSWORD = N'{password}';
GO
USE [{db}];
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'{login}')
    CREATE USER [{login}] FOR LOGIN [{login}];
ALTER ROLE db_datareader ADD MEMBER [{login}];
ALTER ROLE db_datawriter ADD MEMBER [{login}];
GRANT EXECUTE TO [{login}];
PRINT N'otel_app hazır: okuma, yazma ve procedure çalıştırma yetkisi.';
GO
"""
    print(sqlcmd(script, "master").strip())


def backup() -> None:
    """
    Veritabanının tam yedeğini alır (BACKUP DATABASE ... WITH COMPRESSION, CHECKSUM).

    Dosya SQL Server'ın kendi diskine, sunucunun varsayılan yedek klasörüne yazılır (Linux
    konteynerinde /var/opt/mssql/data/). Docker'da bu klasör mssql-data volume'unun içindedir:
    konteyner silinse de kalır. Mac'e kopyalamak için (dosya adı komutun çıktısında yazar):
        docker cp otel-sql:/var/opt/mssql/data/<dosya>.bak ~/Desktop/
    CHECKSUM: yedek yazılırken sayfa bozulması varsa hata verir; bozuk yedekle yanlış güven olmaz.
    Geri yükleme: RESTORE DATABASE AnadoluHotels FROM DISK = N'...' WITH REPLACE (docs/deploy.md).
    """
    db = env("MSSQL_DB", "AnadoluHotels")
    script = f"""
-- Sunucunun varsayılan yedek klasörü (Linux konteynerinde /var/opt/mssql/data/); sona / eklenir.
DECLARE @dir nvarchar(200) = CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS nvarchar(200));
IF RIGHT(@dir, 1) NOT IN (N'/', N'\\') SET @dir += N'/';
DECLARE @file nvarchar(260) = CONCAT(@dir, N'{db}_', FORMAT(SYSDATETIME(), 'yyyyMMdd_HHmmss'), N'.bak');
BACKUP DATABASE [{db}] TO DISK = @file WITH COMPRESSION, CHECKSUM, INIT, STATS = 25;
PRINT CONCAT(N'Yedek alındı: ', @file);
GO
"""
    print(sqlcmd(script, "master").strip())


BUNDLE_FILE = DB_DIR / "anadolu_hotels_tam_kurulum.sql"


def build_bundle() -> str:
    """
    bootstrap + bütün migration'lar + örnek veri -> tek SQL metni.

    NEDEN? Ödev "tabloları, tetikleyicileri, prosedürleri, görünümleri ve örnek veriyi içeren SQL
    betiği" istiyor. Projede bunlar sıralı ayrı dosyalardır (migration yaklaşımı); hoca veya bir
    değerlendirici Python kurmadan tek dosyayla kurabilsin diye aynı dosyalar aynı sırayla
    birleştirilir. İçerik migrate komutuyla BİREBİR aynıdır: her migration yine kendi
    transaction'ına sarılır ve schema_migrations'a yazılır (sonradan migrate.py ile devam edilebilir).
    Testler (database/tests) dahil değildir; onlar kurulum değil doğrulamadır.
    CI, depodaki dosyanın bu fonksiyonun çıktısıyla aynı olduğunu denetler ("database" işi).
    """
    parts = [
        "-- =============================================================================\n"
        "-- Anadolu Hotels: TEK DOSYALIK KURULUM BETİĞİ (SQL Server 2022)\n"
        "-- Bu dosya scripts/migrate.py bundle ile ÜRETİLİR; elle düzenlemeyin.\n"
        "-- İçerik: database/bootstrap.sql + database/migrations/V*.sql + database/seed/*.sql\n"
        "-- Çalıştırma (sqlcmd):  sqlcmd -S localhost -U sa -C -I -f 65001 -i anadolu_hotels_tam_kurulum.sql\n"
        "-- SSMS'te: Query > SQLCMD Mode açık olmalı (aşağıdaki :setvar satırı için).\n"
        "-- Boş bir sunucuda çalıştırılmalıdır; migration'lar zaten uygulanmışsa ilk INSERT\n"
        "-- schema_migrations'ta birincil anahtar hatası verir (bu durumda migrate.py kullanın).\n"
        "-- =============================================================================\n"
        ":setvar DbName AnadoluHotels\n"
        "SET QUOTED_IDENTIFIER ON;\nGO\n",
        "-- ----- database/bootstrap.sql -----\n" + (DB_DIR / "bootstrap.sql").read_text(encoding="utf-8").rstrip() + "\nGO\n",
        "USE [$(DbName)];\nGO\n",
    ]
    for path in sorted((DB_DIR / "migrations").glob("V*.sql")):
        match = VERSION_RE.match(path.name)
        if not match:
            sys.exit(f"HATA: geçersiz migration adı {path.name}")
        parts.append(f"-- ----- database/migrations/{path.name} -----\n"
                     + wrap_in_transaction(path.read_text(encoding="utf-8"), match.group(1), path.name))
    for path in sorted((DB_DIR / "seed").glob("*.sql")):
        parts.append(f"-- ----- database/seed/{path.name} -----\n"
                     + path.read_text(encoding="utf-8").rstrip() + "\nGO\n")
    return "\n".join(parts)


def bundle() -> None:
    """Tek dosyalık kurulum betiğini yazar (bağlantı gerektirmez)."""
    BUNDLE_FILE.write_text(build_bundle(), encoding="utf-8")
    print(f"Yazıldı: {BUNDLE_FILE.relative_to(ROOT)}")


def run_dir(sub: str) -> None:
    """
    database/<sub>/ altındaki .sql dosyalarını ad sırasıyla çalıştırır.
      sub="seed"  : örnek veri; bir dosya hata verirse durur (sonrakiler ona bağlı olabilir).
      sub="tests" : testler; hepsi çalıştırılır, en sonda kalanlar listelenir.
      sub="benchmark": indeks ölçümü; seed gibi ilk hatada durur.
    Test dosyaları başarısızlıkta THROW eder; sqlcmd -b sayesinde bu çıkış koduna yansır.
    """
    db = env("MSSQL_DB", "AnadoluHotels")
    folder = DB_DIR / sub
    files = sorted(folder.glob("*.sql")) if folder.exists() else []
    if not files:
        print(f"{sub}: çalıştırılacak dosya yok")
        return
    failed = []
    for path in files:
        try:
            out = sqlcmd(path.read_text(encoding="utf-8"), db)
            print(f"GEÇTİ   {sub}/{path.name}")
            for line in out.splitlines():      # PRINT mesajlarını girintili göster
                if line.strip():
                    print(f"        {line}")
        except RuntimeError:
            print(f"KALDI   {sub}/{path.name}")
            failed.append(path.name)
            if sub != "tests":
                break
    if failed:
        sys.exit(f"{len(failed)} dosya başarısız: {', '.join(failed)}")


def main() -> None:
    """Komut satırındaki tek argümana göre ilgili adım(lar)ı çalıştırır."""
    commands = {
        "bootstrap": [bootstrap],
        "migrate": [migrate],
        "seed": [lambda: run_dir("seed")],
        "test": [lambda: run_dir("tests")],
        "all": [bootstrap, migrate, lambda: run_dir("seed"), lambda: run_dir("tests")],
        # Benchmark ayrı komut: ölçüm uzun sürer ve kendi veritabanını kurar (8. gün, Efe).
        "benchmark": [lambda: run_dir("benchmark")],
        # 17. gün: canlı ortam işletimi için (docs/deploy.md).
        "app-user": [app_user],
        "backup": [backup],
        "bundle": [bundle],
    }
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        sys.exit(__doc__)  # yanlış kullanımda yardım metnini göster
    try:
        for step in commands[sys.argv[1]]:
            step()
    except RuntimeError as exc:
        sys.exit(f"HATA: {exc}")


if __name__ == "__main__":
    main()
