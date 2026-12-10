"""Rebuild every output of the project from data/raw/online_retail_ii.zip.

Steps (each is also runnable on its own):
  1. src/load_raw.py             workbook -> SQLite landing table (checksum-verified; cached)
  2. src/run_sql.py              numbered SQL scripts: profiling, cleaning, star schema, analysis,
                                 reconciliation checks; exports results/*.csv
  3. src/validate_with_pandas.py independent pandas re-computation of the headline numbers
  4. src/make_charts.py          visuals/*.png from results/*.csv
  5. src/make_sample.py          data/sample/online_retail_ii_sample.csv
  6. tests (pytest)              data-quality rules and headline metrics
  7. scripts/build_report_pdf.py reports/report.md -> reports/final_report.pdf (needs Chrome)

Usage:
  python run_all.py               # everything (reuses the cached landing table if present)
  python run_all.py --reload      # also re-parse the Excel workbook (several minutes)
  python run_all.py --skip-pdf    # skip the PDF step (e.g. no Chrome installed)
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def step(label: str, args: list[str]) -> None:
    print(f"\n=== {label} ===", flush=True)
    started = time.time()
    result = subprocess.run([sys.executable, *args], cwd=ROOT)
    if result.returncode != 0:
        sys.exit(f"Step failed: {label}")
    print(f"--- done in {time.time() - started:,.0f} s", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description="Rebuild all project outputs")
    parser.add_argument("--reload", action="store_true", help="re-parse the workbook")
    parser.add_argument("--skip-pdf", action="store_true", help="do not render the PDF report")
    args = parser.parse_args()

    if not (ROOT / "data" / "raw" / "online_retail_ii.zip").exists():
        sys.exit("data/raw/online_retail_ii.zip not found. Run: python scripts/download_data.py")
    step("1/7 load raw workbook", ["src/load_raw.py", *(["--force"] if args.reload else [])])
    step("2/7 SQL pipeline", ["src/run_sql.py"])
    step("3/7 cross-validation in pandas", ["src/validate_with_pandas.py"])
    step("4/7 charts", ["src/make_charts.py"])
    step("5/7 sample extract", ["src/make_sample.py"])
    step("6/7 tests", ["-m", "pytest", "-q", "tests"])
    if not args.skip_pdf:
        step("7/7 PDF report", ["scripts/build_report_pdf.py"])
    print("\nAll steps completed.")


if __name__ == "__main__":
    main()
