#!/usr/bin/env python3
"""Anadolu Hotels veritabanı kurulum aracı.

Yalnızca Python standart kütüphanesi ve sqlcmd kullanır.

  python3 scripts/migrate.py bootstrap   # veritabanı + schema_migrations
  python3 scripts/migrate.py migrate     # database/migrations/V*.sql, sırayla, bir kez
  python3 scripts/migrate.py seed        # database/seed/*.sql, sırayla
  python3 scripts/migrate.py test        # database/tests/*.sql; bir test THROW ederse çıkış kodu 1
  python3 scripts/migrate.py all         # hepsi

Bağlantı ortam değişkenlerinden okunur (şifre komut satırına yazılmaz):
  MSSQL_SERVER   (varsayılan localhost,1433)
  MSSQL_USER     (varsayılan sa)
  MSSQL_PASSWORD (zorunlu)
  MSSQL_DB       (varsayılan AnadoluHotels)
  SQLCMD         sqlcmd komutu (varsayılan "sqlcmd"); ör. "docker exec -i -e SQLCMDPASSWORD otel_mssql /opt/mssql-tools18/bin/sqlcmd"

Her migration tek transaction içinde çalışır; hata olursa tamamı geri alınır ve
schema_migrations'a yazılmaz. Uygulanmış bir migration dosyası değiştirilmez; düzeltme yeni V dosyasıdır.
"""
from __future__ import annotations

import os
import re
import shlex
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_DIR = ROOT / "database"
VERSION_RE = re.compile(r"^(V\d{3})__([a-z0-9_]+)\.sql$")


def env(name: str, default: str | None = None) -> str:
    value = os.environ.get(name, default)
    if value is None or value == "":
        sys.exit(f"HATA: {name} ortam değişkeni tanımlı değil")
    return value


def sqlcmd(script: str, database: str, variables: dict[str, str] | None = None) -> str:
    """Betiği stdin üzerinden sqlcmd'ye verir; hata olursa çıkar."""
    cmd = shlex.split(os.environ.get("SQLCMD", "sqlcmd")) + [
        "-S", env("MSSQL_SERVER", "localhost,1433"),
        "-U", env("MSSQL_USER", "sa"),
        "-d", database,
        "-b",          # hata olursa sıfırdan farklı çıkış kodu
        "-C",          # yerel/CI sertifikasına güven
        "-I",          # QUOTED_IDENTIFIER ON
        "-h", "-1",    # başlık satırı yok
        "-W",          # sondaki boşlukları kırp
        "-f", "65001", # UTF-8
    ]
    for key, value in (variables or {}).items():
        cmd += ["-v", f"{key}={value}"]
    proc = subprocess.run(
        cmd,
        input=script.encode("utf-8"),
        capture_output=True,
        env={**os.environ, "SQLCMDPASSWORD": env("MSSQL_PASSWORD")},
    )
    out = proc.stdout.decode("utf-8", "replace") + proc.stderr.decode("utf-8", "replace")
    if proc.returncode != 0:
        print(out)
        raise RuntimeError(f"sqlcmd çıkış kodu {proc.returncode}")
    return out


def bootstrap() -> None:
    db = env("MSSQL_DB", "AnadoluHotels")
    script = (DB_DIR / "bootstrap.sql").read_text(encoding="utf-8")
    print(sqlcmd(script, "master", {"DbName": db}).strip())


def applied_versions(db: str) -> set[str]:
    out = sqlcmd("SET NOCOUNT ON; SELECT version FROM dbo.schema_migrations;\nGO\n", db)
    return {line.strip() for line in out.splitlines() if line.strip()}


def wrap_in_transaction(body: str, version: str, file_name: str) -> str:
    """Migration'ı tek transaction'a sarar; GO sınırları korunur."""
    safe_name = file_name.replace("'", "''")
    return (
        "SET XACT_ABORT ON;\nBEGIN TRANSACTION;\nGO\n"
        f"{body.rstrip()}\nGO\n"
        f"INSERT INTO dbo.schema_migrations(version, file_name) VALUES ('{version}', N'{safe_name}');\n"
        "COMMIT TRANSACTION;\nGO\n"
    )


def migrate() -> None:
    db = env("MSSQL_DB", "AnadoluHotels")
    done = applied_versions(db)
    files = sorted((DB_DIR / "migrations").glob("V*.sql"))
    seen: set[str] = set()
    for path in files:
        match = VERSION_RE.match(path.name)
        if not match:
            sys.exit(f"HATA: geçersiz migration adı {path.name} (beklenen V001__ad.sql)")
        version = match.group(1)
        if version in seen:
            sys.exit(f"HATA: {version} numarası iki kez kullanılmış")
        seen.add(version)
        if version in done:
            print(f"atlandı  {path.name}")
            continue
        sqlcmd(wrap_in_transaction(path.read_text(encoding="utf-8"), version, path.name), db)
        print(f"uygulandı {path.name}")


def run_dir(sub: str) -> None:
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
            for line in out.splitlines():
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
    commands = {
        "bootstrap": [bootstrap],
        "migrate": [migrate],
        "seed": [lambda: run_dir("seed")],
        "test": [lambda: run_dir("tests")],
        "all": [bootstrap, migrate, lambda: run_dir("seed"), lambda: run_dir("tests")],
    }
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        sys.exit(__doc__)
    try:
        for step in commands[sys.argv[1]]:
            step()
    except RuntimeError as exc:
        sys.exit(f"HATA: {exc}")


if __name__ == "__main__":
    main()
