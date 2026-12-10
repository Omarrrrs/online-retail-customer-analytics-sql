"""Project paths and constants shared by the pipeline scripts.

All paths are relative to the repository root, so the project runs from any clone location.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

RAW_DIR = ROOT / "data" / "raw"
INTERIM_DIR = ROOT / "data" / "interim"
SAMPLE_DIR = ROOT / "data" / "sample"
SQL_DIR = ROOT / "sql"
RESULTS_DIR = ROOT / "results"
VISUALS_DIR = ROOT / "visuals"

RAW_ZIP = RAW_DIR / "online_retail_ii.zip"
RAW_XLSX_NAME = "online_retail_II.xlsx"
# Two SQLite files: the landing table is parsed once and cached; the warehouse is rebuilt every run.
RAW_DB_PATH = INTERIM_DIR / "raw.db"
DB_PATH = INTERIM_DIR / "warehouse.db"

# Source file published by the UCI Machine Learning Repository (dataset id 502).
SOURCE_URL = "https://archive.ics.uci.edu/static/public/502/online+retail+ii.zip"
RAW_ZIP_SHA256 = "572e36277c2390fbfde10664750731e0a86f55e33470d91919085f0408e67bfb"

SHEETS = ("Year 2009-2010", "Year 2010-2011")
EXPECTED_HEADER = (
    "Invoice", "StockCode", "Description", "Quantity",
    "InvoiceDate", "Price", "Customer ID", "Country",
)
# UCI states 1,067,371 instances; the two sheets' declared dimensions agree.
EXPECTED_RAW_ROWS = 1_067_371
