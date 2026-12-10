"""Headline metrics quoted in README.md and reports/report.md.

If a pipeline change moves one of these numbers, this test fails, so the written findings cannot
silently drift away from the reproducible outputs.
"""
from __future__ import annotations

import pytest

Y1, Y2 = "Y1 (Dec 2009 - Nov 2010)", "Y2 (Dec 2010 - Nov 2011)"


def row(frame, column, value):
    match = frame[frame[column] == value]
    assert len(match) == 1, f"{column} = {value!r} not found exactly once"
    return match.iloc[0]


def test_net_revenue_totals(results):
    t = results("bq1_period_totals")
    assert row(t, "analysis_year", Y1)["net_revenue"] == pytest.approx(9_320_662.11, abs=0.01)
    assert row(t, "analysis_year", Y2)["net_revenue"] == pytest.approx(9_533_635.06, abs=0.01)
    assert t["net_revenue"][t["analysis_year"].str.startswith("All")].iloc[0] == pytest.approx(19_318_483.26, abs=0.01)
    assert row(t, "analysis_year", Y2)["pct_revenue_unidentified"] == pytest.approx(16.46)


def test_driver_decomposition(results):
    d = results("bq1_driver_decomposition").set_index("sort_order")
    assert d.loc[1, "pct_change"] == pytest.approx(2.28)
    assert d.loc[3, "pct_change"] == pytest.approx(-0.95)
    assert d.loc[4, "pct_change"] == pytest.approx(0.94)
    assert d.loc[5, "pct_change"] == pytest.approx(-4.33)
    assert d.loc[6, "pct_change"] == pytest.approx(2.57)
    # the three log-point drivers add up to the identified-revenue change
    assert d.loc[[4, 5, 6], "log_points"].sum() == pytest.approx(d.loc[3, "log_points"], abs=0.02)


def test_retention_headlines(results):
    r = results("bq2_retention_summary")
    assert row(r, "metric", "Y1 -> Y2 customer retention")["value_pct"] == pytest.approx(63.69)
    nrr = r[r["metric"].str.startswith("Net revenue retention")].iloc[0]
    assert nrr["value_pct"] == pytest.approx(80.93)
    m1 = r[r["metric"] == "Month-1 retention (size-weighted)"].set_index("population")["value_pct"]
    assert m1["Y1 cohorts (Jan-Nov 2010)"] == pytest.approx(20.21)
    assert m1["Y2 cohorts (Dec 2010-Nov 2011)"] == pytest.approx(23.17)


def test_cohort_matrix_shape(results):
    c = results("bq2_cohort_retention")
    assert (c.loc[c["months_since_first"] == 0, "retention_pct"] == 100).all()
    assert c["retention_pct"].between(0, 100).all()
    assert c.loc[c["is_left_censored"] == 1, "cohort_month"].unique().tolist() == ["2009-12"]


def test_concentration(results):
    c = results("bq3_concentration_summary")
    y2 = c[(c["analysis_year"] == Y2) & (c["entity"] == "customers")].iloc[0]
    assert y2["top_1pct_share"] == pytest.approx(29.70)
    assert y2["top_10pct_share"] == pytest.approx(59.68)
    assert y2["top_20pct_share"] == pytest.approx(73.44)
    p = results("bq3_customer_pareto")
    for _, curve in p.groupby("analysis_year"):
        cum = curve.sort_values("pct_of_customers")["cum_pct_of_net_revenue"]
        # rises while customers have positive net revenue; the few customers whose
        # cancellations exceed their purchases pull the tail back down to exactly 100%
        assert cum.iloc[:90].is_monotonic_increasing
        assert cum.iloc[-1] == pytest.approx(100) and cum.max() < 101


def test_rfm_segments(results):
    s = results("bq4_segment_summary").set_index("segment")
    assert s["customers"].sum() == 5_868
    assert s["pct_net_revenue"].sum() == pytest.approx(100, abs=0.05)
    assert s.loc["1 Champions", "pct_customers"] == pytest.approx(23.70)
    assert s.loc["1 Champions", "pct_net_revenue"] == pytest.approx(69.73)
    assert s.loc["5 At risk", "net_revenue"] == pytest.approx(1_314_058.41, abs=0.01)


def test_cancellations(results):
    s = results("bq5_summary").set_index("analysis_year")
    assert s.loc[Y1, "cancellation_rate_pct"] == pytest.approx(5.26)
    assert s.loc[Y2, "cancellation_rate_pct"] == pytest.approx(3.56)
    assert s.loc[Y1, "merch_cancellation_rate_pct"] == pytest.approx(2.56)
    assert s.loc[Y2, "merch_cancellation_rate_pct"] == pytest.approx(2.38)


def test_uk_vs_international_retention(results):
    t = results("bq6_retention_test").iloc[0]
    assert t["uk_retention_pct"] == pytest.approx(63.26)
    assert t["intl_retention_pct"] == pytest.approx(69.02)
    assert t["z_statistic"] == pytest.approx(2.077)
    x = results("validation_cross_check")
    p = x.loc[x["metric"] == "UK vs international retention two-sided p-value", "pandas_value"].iloc[0]
    assert p == pytest.approx(0.0378, abs=0.0001)
