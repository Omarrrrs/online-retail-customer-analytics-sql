"""Write a small, reproducible random sample of the raw data to data/sample/.

The full workbook (45 MB) is not stored in the repository. This 1,000-row extract lets a reader
see the raw structure (including cancellations, missing Customer IDs and non-product codes)
without downloading the source. Rows are drawn uniformly at random from both sheets with a
fixed seed; values are written exactly as loaded, under the workbook's original column names,
plus a `Sheet` column naming the source sheet. Licence and attribution: data/README.md.

Usage: python src/make_sample.py
"""
from __future__ import annotations

import sqlite3
import sys
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent))
import config  # noqa: E402

SAMPLE_ROWS = 1_000
SEED = 20261210
OUTPUT = config.SAMPLE_DIR / "online_retail_ii_sample.csv"


def main() -> None:
    with sqlite3.connect(config.RAW_DB_PATH) as con:
        keys = pd.read_sql_query("SELECT source_sheet, source_row FROM raw_online_retail", con)
        chosen = keys.sample(n=SAMPLE_ROWS, random_state=SEED)
        con.execute("CREATE TEMP TABLE pick (source_sheet TEXT, source_row INTEGER)")
        con.executemany("INSERT INTO pick VALUES (?, ?)", chosen.itertuples(index=False, name=None))
        sample = pd.read_sql_query(
            """
            SELECT r.source_sheet AS "Sheet", r.invoice AS "Invoice", r.stock_code AS "StockCode",
                   r.description AS "Description", r.quantity AS "Quantity",
                   r.invoice_date AS "InvoiceDate", r.price AS "Price",
                   r.customer_id AS "Customer ID", r.country AS "Country"
            FROM raw_online_retail AS r
            JOIN pick USING (source_sheet, source_row)
            ORDER BY r.source_sheet, r.source_row
            """, con)
    sample["Customer ID"] = sample["Customer ID"].astype("Int64")   # keep IDs as integers
    config.SAMPLE_DIR.mkdir(parents=True, exist_ok=True)
    sample.to_csv(OUTPUT, index=False)
    print(f"Wrote {OUTPUT.relative_to(config.ROOT)} ({len(sample):,} rows)")


if __name__ == "__main__":
    main()
