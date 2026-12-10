"""Data-quality rules: the raw load is complete and the clean model obeys the cleaning plan."""
from __future__ import annotations

import pandas as pd
import pytest

from conftest import config, scalar


# --- raw load -----------------------------------------------------------------------------
def test_raw_row_count_matches_uci(db):
    assert scalar(db, "SELECT COUNT(*) FROM raw_online_retail") == 1_067_371


def test_rows_per_sheet(db):
    rows = dict(db.execute("SELECT source_sheet, COUNT(*) FROM raw_online_retail GROUP BY 1").fetchall())
    assert rows == {"Year 2009-2010": 525_461, "Year 2010-2011": 541_910}


def test_raw_load_checksum_recorded(db):
    assert scalar(db, "SELECT DISTINCT source_sha256 FROM meta_raw_load") == config.RAW_ZIP_SHA256


def test_sheet_overlap_is_an_exact_duplicate(results):
    overlap = results("profile_sheet_overlap")
    assert overlap["rows_in_window"].nunique() == 1
    assert (overlap["rows_identical_in_other_sheet"] == overlap["rows_in_window"]).all()


# --- cleaning rules (fact table) ------------------------------------------------------------
@pytest.mark.parametrize("description, sql", [
    ("no sheet-overlap rows", "SELECT COUNT(*) FROM stg_lines WHERE exclusion_reason IS NULL AND is_sheet_overlap = 1"),
    ("no bad-debt (A) invoices", "SELECT COUNT(*) FROM fact_sales_line WHERE invoice_no LIKE 'A%'"),
    ("no zero or negative prices", "SELECT COUNT(*) FROM fact_sales_line WHERE unit_price <= 0"),
    ("sales positive, cancellations negative",
     "SELECT COUNT(*) FROM fact_sales_line WHERE (txn_type = 'sale' AND quantity <= 0) "
     "OR (txn_type = 'cancellation' AND quantity >= 0)"),
    ("cancellations are exactly the C invoices",
     "SELECT COUNT(*) FROM fact_sales_line WHERE (txn_type = 'cancellation') <> (invoice_no LIKE 'C%')"),
    ("no fees, internal codes or vouchers",
     "SELECT COUNT(*) FROM fact_sales_line f JOIN dim_product p USING (product_key) "
     "WHERE p.stock_code IN ('AMAZONFEE','BANK CHARGES','CRUK','B','ADJUST','ADJUST2','S','TEST001',"
     "'TEST002','GIFT') OR p.stock_code LIKE 'GIFT\\_0001\\_%' ESCAPE '\\'"),
    ("dates inside the data window",
     "SELECT COUNT(*) FROM fact_sales_line WHERE date_key NOT BETWEEN 20091201 AND 20111209"),
    ("stock codes are upper case", "SELECT COUNT(*) FROM dim_product WHERE stock_code <> UPPER(stock_code)"),
])
def test_cleaning_rule_holds(db, description, sql):
    assert scalar(db, sql) == 0, description


def test_order_entry_error_pairs_net_to_zero(db):
    rows, value = db.execute(
        "SELECT COUNT(*), ROUND(SUM(line_value), 2) FROM stg_lines WHERE exclusion_reason LIKE 'R09%'").fetchone()
    assert rows == 8 and value == 0


def test_every_fact_row_joins_each_dimension_once(db):
    n_fact = scalar(db, "SELECT COUNT(*) FROM fact_sales_line")
    n_joined = scalar(db, """
        SELECT COUNT(*) FROM fact_sales_line f
        JOIN dim_customer cu USING (customer_key) JOIN dim_product p USING (product_key)
        JOIN dim_country co USING (country_key) JOIN dim_date d USING (date_key)""")
    assert n_joined == n_fact


def test_fact_order_grain_is_one_row_per_invoice(db):
    assert scalar(db, "SELECT COUNT(*) - COUNT(DISTINCT invoice_no) FROM fact_order") == 0


# --- audit trail and reconciliation checks (from results/, always run) ------------------------
def test_cleaning_audit_is_consistent(results):
    audit = results("cleaning_audit")
    start = audit.iloc[0]
    removed = audit["rows_removed"].sum()
    assert start["rows_remaining"] == 1_067_371
    assert audit["rows_remaining"].iloc[-1] == start["rows_remaining"] - removed
    assert audit["rows_remaining"].is_monotonic_decreasing


@pytest.mark.parametrize("name", ["check_model", "check_analysis"])
def test_sql_reconciliation_checks_pass(results, name):
    checks = results(name)
    failed = checks.loc[checks["passed"] != 1, "check_name"].tolist()
    assert not failed, f"failed checks: {failed}"


def test_pandas_cross_check_matches_sql(results):
    table = results("validation_cross_check")
    compared = table[table["match"] != "pandas only"]
    assert len(compared) >= 25
    assert (compared["match"] == "yes").all(), compared[compared["match"] != "yes"]


def test_sample_extract_shape():
    sample = pd.read_csv(config.SAMPLE_DIR / "online_retail_ii_sample.csv")
    assert len(sample) == 1_000
    assert list(sample.columns) == ["Sheet", "Invoice", "StockCode", "Description", "Quantity",
                                    "InvoiceDate", "Price", "Customer ID", "Country"]
