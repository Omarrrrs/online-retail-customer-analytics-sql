"""Load the Online Retail II workbook into the SQLite landing table `raw_online_retail` (data/interim/raw.db).

This is the only step in which Python touches the data values. It:
  1. verifies the SHA-256 checksum of data/raw/online_retail_ii.zip,
  2. extracts the workbook to data/interim/ (gitignored; deleted again after loading),
  3. streams both sheets with openpyxl (read-only mode) and inserts every row unchanged,
     except that Excel date-times are written as ISO-8601 text,
  4. records rows per sheet in `meta_raw_load` and checks the total against UCI's instance count.

Usage: python src/load_raw.py [--force]
Without --force, an existing landing table with the expected row count is reused, because parsing
the 45 MB workbook takes several minutes.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import sqlite3
import sys
import time
import zipfile
from pathlib import Path

from openpyxl import load_workbook

sys.path.insert(0, str(Path(__file__).resolve().parent))
import config  # noqa: E402

BATCH_SIZE = 50_000
INSERT_SQL = (
    "INSERT INTO raw_online_retail (source_sheet, source_row, invoice, stock_code, description, "
    "quantity, invoice_date, price, customer_id, country) VALUES (?,?,?,?,?,?,?,?,?,?)"
)


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def to_db_value(value):
    """Keep workbook values as they are; only date-times become ISO-8601 text."""
    if isinstance(value, dt.datetime):
        return value.strftime("%Y-%m-%d %H:%M:%S")
    return value


def raw_table_is_complete(con: sqlite3.Connection) -> bool:
    try:
        (n,) = con.execute("SELECT COUNT(*) FROM raw_online_retail").fetchone()
        (sha,) = con.execute("SELECT DISTINCT source_sha256 FROM meta_raw_load").fetchone()
    except (sqlite3.OperationalError, TypeError):
        return False
    return n == config.EXPECTED_RAW_ROWS and sha == config.RAW_ZIP_SHA256


def extract_workbook() -> Path:
    target = config.INTERIM_DIR / config.RAW_XLSX_NAME
    if not target.exists():
        with zipfile.ZipFile(config.RAW_ZIP) as archive:
            archive.extract(config.RAW_XLSX_NAME, config.INTERIM_DIR)
    return target


def load(force: bool = False) -> None:
    if not config.RAW_ZIP.exists():
        sys.exit(f"Missing {config.RAW_ZIP.relative_to(config.ROOT)}. Run: python scripts/download_data.py")
    actual = sha256_of(config.RAW_ZIP)
    if actual != config.RAW_ZIP_SHA256:
        sys.exit(f"Checksum mismatch for {config.RAW_ZIP.name}: {actual}")

    config.INTERIM_DIR.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(config.RAW_DB_PATH)
    if not force and raw_table_is_complete(con):
        print("raw_online_retail already loaded and verified; skipping workbook parse (use --force to reload)")
        con.close()
        return

    con.executescript((config.SQL_DIR / "00_create_raw_table.sql").read_text(encoding="utf-8"))
    xlsx = extract_workbook()
    started = time.time()
    workbook = load_workbook(xlsx, read_only=True, data_only=True)
    if tuple(workbook.sheetnames) != config.SHEETS:
        sys.exit(f"Unexpected sheets: {workbook.sheetnames}")

    for sheet_name in config.SHEETS:
        rows = workbook[sheet_name].iter_rows(values_only=True)
        header = tuple(next(rows))
        if header != config.EXPECTED_HEADER:
            sys.exit(f"Unexpected header in {sheet_name}: {header}")
        batch, loaded = [], 0
        for excel_row, values in enumerate(rows, start=2):
            if all(v is None for v in values):
                continue  # trailing empty rows written by Excel; none are expected
            batch.append((sheet_name, excel_row, *(to_db_value(v) for v in values)))
            if len(batch) >= BATCH_SIZE:
                con.executemany(INSERT_SQL, batch)
                loaded += len(batch)
                batch.clear()
        con.executemany(INSERT_SQL, batch)
        loaded += len(batch)
        con.execute(
            "INSERT INTO meta_raw_load VALUES (?,?,?,?,?)",
            (config.RAW_ZIP.name, actual, sheet_name, loaded, "|".join(header)),
        )
        con.commit()
        print(f"  {sheet_name}: {loaded:,} rows")
    workbook.close()
    xlsx.unlink()  # the extracted 45 MB copy is no longer needed; the zip stays in data/raw/

    (total,) = con.execute("SELECT COUNT(*) FROM raw_online_retail").fetchone()
    con.close()
    print(f"Loaded {total:,} rows in {time.time() - started:,.0f} s")
    if total != config.EXPECTED_RAW_ROWS:
        sys.exit(f"Row count {total:,} differs from the documented {config.EXPECTED_RAW_ROWS:,}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--force", action="store_true", help="re-parse the workbook even if loaded")
    load(parser.parse_args().force)
