"""Build the SQLite warehouse by running the numbered SQL scripts, then export result tables.

All cleaning, modelling and analysis logic lives in sql/. This script only:
  1. creates a fresh data/interim/warehouse.db and attaches the cached landing table (raw.db),
  2. executes the SQL files listed in SQL_PIPELINE, in order,
  3. exports every table whose name starts with `rpt_` to results/<name>.csv.

Usage: python src/run_sql.py
"""
from __future__ import annotations

import csv
import sqlite3
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import config  # noqa: E402

SQL_PIPELINE = [
    "01_profile_raw.sql",
    "02_staging.sql",
    "03_clean.sql",
    "04_star_schema.sql",
    "checks/01_model_reconciliation.sql",
    "05_eda_descriptive.sql",
    "10_bq1_revenue_trend.sql",
    "11_bq2_retention.sql",
    "12_bq3_concentration.sql",
    "13_bq4_rfm_segmentation.sql",
    "14_bq5_cancellations.sql",
    "15_bq6_international.sql",
    "checks/02_analysis_checks.sql",
]


def connect_warehouse(fresh: bool = False) -> sqlite3.Connection:
    if fresh and config.DB_PATH.exists():
        config.DB_PATH.unlink()
    con = sqlite3.connect(config.DB_PATH)
    con.execute("ATTACH DATABASE ? AS raw", (str(config.RAW_DB_PATH),))
    return con


def export_results(con: sqlite3.Connection) -> int:
    config.RESULTS_DIR.mkdir(exist_ok=True)
    tables = [name for (name,) in con.execute(
        "SELECT name FROM main.sqlite_master WHERE type = 'table' AND name LIKE 'rpt\\_%' ESCAPE '\\' ORDER BY name")]
    for table in tables:
        cursor = con.execute(f'SELECT * FROM "{table}"')
        header = [d[0] for d in cursor.description]
        with (config.RESULTS_DIR / f"{table[4:]}.csv").open("w", newline="", encoding="utf-8") as handle:
            writer = csv.writer(handle, lineterminator="\n")
            writer.writerow(header)
            writer.writerows(cursor)
    return len(tables)


def main() -> None:
    if not config.RAW_DB_PATH.exists():
        sys.exit("Landing table missing: run python src/load_raw.py first")
    con = connect_warehouse(fresh=True)
    for name in SQL_PIPELINE:
        started = time.time()
        con.executescript((config.SQL_DIR / name).read_text(encoding="utf-8"))
        print(f"  ran sql/{name:<40} {time.time() - started:6.1f} s")
    con.commit()
    n = export_results(con)
    con.close()
    print(f"Exported {n} result tables to {config.RESULTS_DIR.relative_to(config.ROOT)}/")


if __name__ == "__main__":
    main()
