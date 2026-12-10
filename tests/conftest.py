"""Shared fixtures.

Tests on results/*.csv always run (the CSVs are part of the repository). Tests that query the
SQLite warehouse are skipped when data/interim/warehouse.db has not been built
(run `python run_all.py` first).
"""
from __future__ import annotations

import sqlite3
import sys
from pathlib import Path

import pandas as pd
import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
import config  # noqa: E402


@pytest.fixture(scope="session")
def results():
    """Return a loader: results('bq1_monthly') -> DataFrame."""
    def load(name: str) -> pd.DataFrame:
        return pd.read_csv(config.RESULTS_DIR / f"{name}.csv")
    return load


@pytest.fixture(scope="session")
def db():
    if not config.DB_PATH.exists() or not config.RAW_DB_PATH.exists():
        pytest.skip("warehouse not built; run `python run_all.py`")
    con = sqlite3.connect(config.DB_PATH)
    con.execute("ATTACH DATABASE ? AS raw", (str(config.RAW_DB_PATH),))
    yield con
    con.close()


def scalar(con: sqlite3.Connection, sql: str):
    return con.execute(sql).fetchone()[0]
