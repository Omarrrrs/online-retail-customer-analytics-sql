"""Independent cross-check of the headline SQL results with pandas.

The SQL pipeline (sql/) is not reused here. This script reads the untouched landing table
`raw_online_retail` with a plain `SELECT *`, re-implements the documented cleaning rules
(docs/cleaning_log.md) and metric definitions (docs/methodology.md) in pandas, and compares
the outcome with the CSV files that the SQL pipeline exported to results/.

Output: results/validation_cross_check.csv  (metric | sql_value | pandas_value | abs_diff | match)
Exit code 1 if any metric differs by more than its tolerance.

Usage: python src/validate_with_pandas.py
"""
from __future__ import annotations

import sqlite3
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from statsmodels.stats.proportion import proportions_ztest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import config  # noqa: E402

FEE_CODES = {"AMAZONFEE", "BANK CHARGES", "CRUK", "B"}
INTERNAL_CODES = {"ADJUST", "ADJUST2", "S", "TEST001", "TEST002"}
NON_MERCH_CUSTOMER_FACING = {"POST", "DOT", "C2", "C3", "M", "D"}
Y1 = ("2009-12-01", "2010-11-30")
Y2 = ("2010-12-01", "2011-11-30")
SNAPSHOT = pd.Timestamp("2011-12-10")


# --------------------------------------------------------------------------------------
# 1. Load and clean (pandas re-implementation of rules R01-R09)
# --------------------------------------------------------------------------------------
def load_raw() -> pd.DataFrame:
    with sqlite3.connect(config.RAW_DB_PATH) as con:
        raw = pd.read_sql_query("SELECT * FROM raw_online_retail", con)
    df = pd.DataFrame({
        "sheet": raw["source_sheet"],
        "row": raw["source_row"],
        "invoice": raw["invoice"].astype(str),
        "code": raw["stock_code"].astype(str).str.strip().str.upper(),
        "quantity": raw["quantity"].astype("int64"),
        "price": raw["price"].astype(float),
        "ts": pd.to_datetime(raw["invoice_date"]),
        "customer": raw["customer_id"],          # float64 with NaN for missing IDs
        "country": raw["country"].astype(str).str.strip(),
    })
    df["value"] = df["quantity"] * df["price"]
    return df


def clean(df: pd.DataFrame) -> pd.DataFrame:
    overlap = (df["sheet"] == "Year 2010-2011") & (df["ts"] < "2010-12-10")
    is_c = df["invoice"].str.startswith("C")
    is_a = df["invoice"].str.startswith("A")
    stock_adj = (df["quantity"] < 0) & ~is_c & ~is_a
    zero_price = df["price"] == 0
    fees = df["code"].isin(FEE_CODES)
    internal = df["code"].isin(INTERNAL_CODES)
    gift = (df["code"] == "GIFT") | df["code"].str.startswith("GIFT_0001_")
    c_positive = is_c & (df["quantity"] > 0)
    drop = overlap | is_a | stock_adj | zero_price | fees | internal | gift | c_positive
    kept = df.loc[~drop].copy()
    kept["is_cancel"] = kept["invoice"].str.startswith("C")

    # R09: extreme sale line fully reversed by the same customer within one day
    sales = kept[~kept["is_cancel"] & kept["customer"].notna()
                 & ((kept["quantity"] >= 10_000) | (kept["value"] >= 10_000))]
    cancels = kept[kept["is_cancel"] & kept["customer"].notna()]
    pairs = sales.reset_index().merge(cancels.reset_index(), on="customer", suffixes=("_s", "_c"))
    pairs = pairs[
        ((pairs["code_c"] == pairs["code_s"]) | (pairs["code_c"] == "M"))
        & ((pairs["value_c"] + pairs["value_s"]).abs() < 0.005)
        & (pairs["ts_c"] >= pairs["ts_s"])
        & ((pairs["ts_c"] - pairs["ts_s"]) <= pd.Timedelta(days=1))
    ]
    error_idx = set(pairs["index_s"]) | set(pairs["index_c"])
    kept = kept.drop(index=list(error_idx))
    kept["is_product"] = ~kept["code"].isin(NON_MERCH_CUSTOMER_FACING)
    kept["date"] = kept["ts"].dt.normalize()
    kept["month"] = kept["ts"].dt.strftime("%Y-%m")
    return kept


# --------------------------------------------------------------------------------------
# 2. Metrics
# --------------------------------------------------------------------------------------
def in_period(frame: pd.DataFrame, period: tuple[str, str]) -> pd.Series:
    return (frame["date"] >= period[0]) & (frame["date"] <= period[1])


def compute(c: pd.DataFrame) -> dict[str, float]:
    out: dict[str, float] = {}
    ident = c[c["customer"].notna()]
    sales_ident = ident[~ident["is_cancel"]]

    out["clean rows"] = len(c)
    out["net revenue, all data (GBP)"] = c["value"].sum()
    out["net revenue Y1 (GBP)"] = c.loc[in_period(c, Y1), "value"].sum()
    out["net revenue Y2 (GBP)"] = c.loc[in_period(c, Y2), "value"].sum()
    out["sale invoices, all data"] = c.loc[~c["is_cancel"], "invoice"].nunique()
    out["identified customers with >= 1 order"] = sales_ident["customer"].nunique()
    out["identified customers, any clean line"] = ident["customer"].nunique()
    for month in ("2010-11", "2011-04", "2011-11"):
        out[f"net revenue {month} (GBP)"] = c.loc[c["month"] == month, "value"].sum()

    # Cohort month-1 retention
    first = sales_ident.groupby("customer")["date"].min().dt.to_period("M")
    active = sales_ident.assign(m=sales_ident["date"].dt.to_period("M"))[["customer", "m"]].drop_duplicates()
    active = active.join(first.rename("cohort"), on="customer")
    for cohort in ("2010-01", "2010-06", "2011-03"):
        p = pd.Period(cohort, "M")
        members = first[first == p].index
        next_month = active[(active["cohort"] == p) & (active["m"] == p + 1)]["customer"].nunique()
        out[f"month-1 retention, cohort {cohort} (%)"] = 100.0 * next_month / len(members)

    # Y1 -> Y2 customer retention
    y1_buyers = set(sales_ident.loc[in_period(sales_ident, Y1), "customer"])
    y2_buyers = set(sales_ident.loc[in_period(sales_ident, Y2), "customer"])
    out["Y1 -> Y2 customer retention (%)"] = 100.0 * len(y1_buyers & y2_buyers) / len(y1_buyers)

    # Concentration: Y2 identified customers with >= 1 order, valued at Y2 net revenue
    y2_rev = ident.loc[in_period(ident, Y2)].groupby("customer")["value"].sum()
    y2_rev = y2_rev[y2_rev.index.isin(y2_buyers)].sort_values(ascending=False)
    n = len(y2_rev)
    out["top 10% customers share of Y2 identified revenue (%)"] = (
        100.0 * y2_rev.iloc[: int(np.ceil(0.10 * n))].sum() / y2_rev.sum())
    out["top 20% customers share of Y2 identified revenue (%)"] = (
        100.0 * y2_rev.iloc[: int(np.ceil(0.20 * n))].sum() / y2_rev.sum())
    pos = np.sort(y2_rev[y2_rev > 0].to_numpy())
    i = np.arange(1, len(pos) + 1)
    out["Gini, Y2 customers with positive revenue"] = 2 * (i * pos).sum() / (len(pos) * pos.sum()) - (len(pos) + 1) / len(pos)

    # Cancellation rate, Y2
    y2 = c[in_period(c, Y2)]
    out["cancellation rate Y2 (% of gross sales)"] = (
        100.0 * -y2.loc[y2["is_cancel"], "value"].sum() / y2.loc[~y2["is_cancel"], "value"].sum())
    y2p = y2[y2["is_product"]]
    out["merchandise cancellation rate Y2 (%)"] = (
        100.0 * -y2p.loc[y2p["is_cancel"], "value"].sum() / y2p.loc[~y2p["is_cancel"], "value"].sum())

    # RFM segments (full history, identified customers with >= 1 order)
    rfm = pd.DataFrame({
        "last": sales_ident.groupby("customer")["date"].max(),
        "frequency": sales_ident.groupby("customer")["invoice"].nunique(),
    })
    rfm["monetary"] = ident.groupby("customer")["value"].sum().reindex(rfm.index)
    rfm["recency"] = (SNAPSHOT - rfm["last"]).dt.days
    cd_r = rfm["recency"].rank(method="max", pct=True)     # = SQL CUME_DIST() ascending
    r = np.select([cd_r <= 0.2, cd_r <= 0.4, cd_r <= 0.6, cd_r <= 0.8], [5, 4, 3, 2], 1)
    f = np.select([rfm["frequency"] >= 10, rfm["frequency"] >= 5, rfm["frequency"] >= 3,
                   rfm["frequency"] == 2], [5, 4, 3, 2], 1)
    seg = np.select(
        [(r >= 4) & (f >= 4), (r >= 3) & (f >= 3), (r >= 4) & (f <= 2), (r == 3) & (f <= 2),
         (r <= 2) & (f >= 3), (r == 2) & (f <= 2)],
        ["1 Champions", "2 Loyal", "3 New and promising", "4 Needs attention", "5 At risk",
         "6 Hibernating"], "7 Lost")
    rfm["segment"] = seg
    for name, count in rfm["segment"].value_counts().sort_index().items():
        out[f"RFM segment size: {name}"] = count
    champions_share = rfm.loc[rfm["segment"] == "1 Champions", "monetary"].sum() / rfm["monetary"].sum()
    out["RFM Champions share of identified net revenue (%)"] = 100.0 * champions_share

    # UK vs international Y1 -> Y2 retention (primary country = most invoices, ties -> latest)
    inv = (ident.groupby(["customer", "invoice", "country"])["ts"].min().reset_index())
    cc = inv.groupby(["customer", "country"]).agg(n=("invoice", "size"), last=("ts", "max")).reset_index()
    primary = (cc.sort_values(["customer", "n", "last"], ascending=[True, False, False])
                 .drop_duplicates("customer").set_index("customer")["country"])
    y1 = pd.Series(sorted(y1_buyers))
    country = primary.reindex(y1).to_numpy()
    retained = y1.isin(y2_buyers).to_numpy()
    uk = country == "United Kingdom"
    intl = (~uk) & (country != "Unspecified")
    counts = np.array([retained[intl].sum(), retained[uk].sum()])
    nobs = np.array([intl.sum(), uk.sum()])
    z, p_value = proportions_ztest(counts, nobs)
    out["UK Y1 -> Y2 retention (%)"] = 100.0 * counts[1] / nobs[1]
    out["international Y1 -> Y2 retention (%)"] = 100.0 * counts[0] / nobs[0]
    out["UK vs international retention z statistic"] = z
    out["UK vs international retention two-sided p-value"] = p_value
    return out


# --------------------------------------------------------------------------------------
# 3. SQL values (from the exported results) and comparison
# --------------------------------------------------------------------------------------
def sql_values() -> dict[str, float]:
    r = lambda name: pd.read_csv(config.RESULTS_DIR / f"{name}.csv")  # noqa: E731
    audit, totals, monthly = r("cleaning_audit"), r("bq1_period_totals"), r("bq1_monthly")
    cohort, ret, conc = r("bq2_cohort_retention"), r("bq2_retention_summary"), r("bq3_concentration_summary")
    canc, seg, test = r("bq5_summary"), r("bq4_segment_summary"), r("bq6_retention_test")
    sens = r("duplicate_sensitivity")
    t = totals.set_index("analysis_year")
    v: dict[str, float] = {
        "clean rows": audit["rows_remaining"].iloc[-1],
        "net revenue, all data (GBP)": t.loc[t.index.str.startswith("All"), "net_revenue"].iloc[0],
        "net revenue Y1 (GBP)": t.loc[t.index.str.startswith("Y1"), "net_revenue"].iloc[0],
        "net revenue Y2 (GBP)": t.loc[t.index.str.startswith("Y2"), "net_revenue"].iloc[0],
        "sale invoices, all data": t.loc[t.index.str.startswith("All"), "orders_all"].iloc[0],
        "identified customers with >= 1 order": t.loc[t.index.str.startswith("All"), "active_customers"].iloc[0],
        "identified customers, any clean line":
            sens.loc[sens["metric"] == "identified customers", "value_duplicates_kept"].iloc[0],
    }
    for month in ("2010-11", "2011-04", "2011-11"):
        v[f"net revenue {month} (GBP)"] = monthly.loc[monthly["year_month"] == month, "net_revenue"].iloc[0]
    for c in ("2010-01", "2010-06", "2011-03"):
        v[f"month-1 retention, cohort {c} (%)"] = cohort.loc[
            (cohort["cohort_month"] == c) & (cohort["months_since_first"] == 1), "retention_pct"].iloc[0]
    v["Y1 -> Y2 customer retention (%)"] = ret.loc[ret["metric"] == "Y1 -> Y2 customer retention", "value_pct"].iloc[0]
    y2c = conc[(conc["entity"] == "customers") & conc["analysis_year"].str.startswith("Y2")].iloc[0]
    v["top 10% customers share of Y2 identified revenue (%)"] = y2c["top_10pct_share"]
    v["top 20% customers share of Y2 identified revenue (%)"] = y2c["top_20pct_share"]
    v["Gini, Y2 customers with positive revenue"] = y2c["gini_positive_only"]
    y2k = canc[canc["analysis_year"].str.startswith("Y2")].iloc[0]
    v["cancellation rate Y2 (% of gross sales)"] = y2k["cancellation_rate_pct"]
    v["merchandise cancellation rate Y2 (%)"] = y2k["merch_cancellation_rate_pct"]
    for _, row in seg.iterrows():
        v[f"RFM segment size: {row['segment']}"] = row["customers"]
    v["RFM Champions share of identified net revenue (%)"] = seg.loc[
        seg["segment"] == "1 Champions", "pct_net_revenue"].iloc[0]
    v["UK Y1 -> Y2 retention (%)"] = test["uk_retention_pct"].iloc[0]
    v["international Y1 -> Y2 retention (%)"] = test["intl_retention_pct"].iloc[0]
    v["UK vs international retention z statistic"] = test["z_statistic"].iloc[0]
    v["UK vs international retention two-sided p-value"] = np.nan   # not computable in SQLite
    return v


def tolerance(metric: str) -> float:
    """Largest difference explained by the rounding of the exported SQL value."""
    if "(GBP)" in metric:
        return 0.01                       # rounded to pence; float summation order differs
    if "%" in metric:
        return 0.0051                     # percentages exported with 2 decimals
    if "Gini" in metric or "z statistic" in metric:
        return 0.00051                    # exported with 3 decimals
    return 0.0                            # counts must match exactly


def main() -> None:
    cleaned = clean(load_raw())
    pandas_v = compute(cleaned)
    sql_v = sql_values()
    rows = []
    for metric, pv in pandas_v.items():
        sv = sql_v.get(metric, np.nan)
        if np.isnan(sv):
            rows.append((metric, "", round(pv, 6), "", "pandas only"))
            continue
        diff = abs(float(sv) - float(pv))
        rows.append((metric, sv, round(pv, 6), round(diff, 6), "yes" if diff <= tolerance(metric) else "NO"))
    table = pd.DataFrame(rows, columns=["metric", "sql_value", "pandas_value", "abs_diff", "match"])
    table.to_csv(config.RESULTS_DIR / "validation_cross_check.csv", index=False)
    print(table.to_string(index=False))
    failed = table[table["match"] == "NO"]
    if len(failed):
        sys.exit(f"{len(failed)} metric(s) differ between SQL and pandas")
    print(f"All {int((table['match'] == 'yes').sum())} comparable metrics match.")


if __name__ == "__main__":
    main()
