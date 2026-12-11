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
