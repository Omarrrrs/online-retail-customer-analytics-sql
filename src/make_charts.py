"""Draw the report and README charts from the CSV outputs in results/.

Charts read ONLY results/*.csv (produced by the SQL pipeline), so every plotted number can be
traced to a query. Each chart answers one business question; its title states the takeaway.

Usage: python src/make_charts.py
"""
from __future__ import annotations

import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402
from matplotlib.colors import LinearSegmentedColormap  # noqa: E402
from matplotlib.ticker import FuncFormatter, PercentFormatter  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
import config  # noqa: E402

# Palette: categorical slots validated for colour-vision deficiency (adjacent and all pairs).
BLUE, ORANGE, AQUA = "#257de0", "#f47230", "#00b894"
GREY, GRID, INK, INK_2 = "#a3a3a3", "#e6e6e6", "#191919", "#666666"
SEQ_BLUE = ["#f4f8fd", "#cce3fd", "#9dc8f7", "#6aabf1", "#338ced", "#2370cd", "#1757ac", "#0e3d7e"]
SOURCE = "Source: Online Retail II (Chen, 2012), UCI Machine Learning Repository, CC BY 4.0. Own analysis."
Y1_LABEL, Y2_LABEL = "Y1 (Dec 2009 - Nov 2010)", "Y2 (Dec 2010 - Nov 2011)"

plt.rcParams.update({
    "font.family": "DejaVu Sans", "font.size": 10, "text.color": INK,
    "axes.edgecolor": GRID, "axes.labelcolor": INK_2, "axes.titlesize": 13, "axes.titleweight": "bold",
    "axes.titlelocation": "left", "axes.spines.top": False, "axes.spines.right": False,
    "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.8, "grid.linestyle": "-",
    "xtick.color": INK_2, "ytick.color": INK_2, "xtick.major.size": 0, "ytick.major.size": 0,
    "legend.frameon": False, "axes.axisbelow": True, "savefig.dpi": 150, "figure.dpi": 150,
    "lines.solid_capstyle": "round", "lines.solid_joinstyle": "round",
})


def res(name: str) -> pd.DataFrame:
    return pd.read_csv(config.RESULTS_DIR / f"{name}.csv")


def gbp_k(x, _pos=None) -> str:
    return f"£{x / 1000:,.0f}k"


def finish(fig, name: str, note: str = SOURCE) -> None:
    fig.text(0.01, 0.01, note, fontsize=7.5, color=INK_2, ha="left", va="bottom")
    config.VISUALS_DIR.mkdir(exist_ok=True)
    fig.savefig(config.VISUALS_DIR / f"{name}.png", facecolor="white")
    plt.close(fig)
    print(f"  visuals/{name}.png")


def header(fig, title: str, sub: str) -> None:
    """Title (the takeaway) and subtitle (scope), aligned to the figure's left edge."""
    fig.text(0.012, 0.972, title, fontsize=13, fontweight="bold", color=INK, va="top")
    fig.text(0.012, 0.922, sub, fontsize=9.5, color=INK_2, va="top")
    fig.tight_layout(rect=(0, 0.03, 1, 0.885))


# --------------------------------------------------------------------------------------
def monthly_revenue() -> None:
    m = res("bq1_monthly")
    m = m[m["is_partial_month"] == 0].copy()
    m["period"] = np.where(m["year_month"] < "2010-12", Y1_LABEL, Y2_LABEL)
    months = ["Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov"]
    totals = res("bq1_period_totals").set_index("analysis_year")
    fig, ax = plt.subplots(figsize=(10, 5.5))
    for period, colour in ((Y1_LABEL, GREY), (Y2_LABEL, BLUE)):
        values = m.loc[m["period"] == period, "net_revenue"].to_numpy()
        ax.plot(range(12), values, color=colour, linewidth=2, marker="o", markersize=5,
                markeredgecolor="white", markeredgewidth=1.5, label=period)
        total = totals.loc[period, "net_revenue"]
        ax.text(11.25, values[-1], f"{period[:2]}: £{total / 1e6:.2f}M in total",
                va="center", fontsize=9, color=INK)
    ax.set_xticks(range(12), months)
    ax.set_xlim(-0.4, 13.6)
    ax.set_ylim(0, 1.65e6)
    ax.yaxis.set_major_formatter(FuncFormatter(gbp_k))
    ax.set_ylabel("Net revenue per month (GBP)")
    ax.axvspan(8.5, 11.5, color=BLUE, alpha=0.06, linewidth=0)
    y2_share = totals.loc[Y2_LABEL, "pct_revenue_sep_to_nov"]
    ax.text(10, 0.08e6, f"Sep-Nov: {y2_share:.1f}% of Y2 revenue", ha="center", fontsize=9, color=INK_2)
    ax.legend(loc="upper left", ncol=2)
    header(fig, "Net revenue was flat year on year; both years peak in September to November",
           "Monthly net revenue (sales minus cancellations), two comparable 12-month periods. "
                 "December 2011 (9 days of data) is excluded.")
    finish(fig, "monthly_net_revenue")


def revenue_drivers() -> None:
    d = res("bq1_driver_decomposition").set_index("sort_order")
    items = [
        ("Active identified customers", d.loc[4, "log_points"]),
        ("Orders per customer", d.loc[5, "log_points"]),
        ("Net revenue per order", d.loc[6, "log_points"]),
        ("= Identified-customer net revenue", d.loc[3, "log_points"]),
        ("Unidentified (guest) net revenue", d.loc[2, "log_points"]),
        ("All net revenue", d.loc[1, "log_points"]),
    ]
    labels = [i[0] for i in items][::-1]
    values = np.array([i[1] for i in items])[::-1]
    colours = [BLUE if v >= 0 else ORANGE for v in values]
    fig, ax = plt.subplots(figsize=(10, 5.5))
    ax.barh(labels, values, color=colours, height=0.5)
    for y, v in enumerate(values):
        ax.text(v + (0.4 if v >= 0 else -0.4), y, f"{v:+.2f}", va="center",
                ha="left" if v >= 0 else "right", fontsize=9.5, color=INK)
    ax.axvline(0, color=INK_2, linewidth=0.8)
    ax.axhline(2.5, color=GRID, linewidth=1)
    ax.set_xlim(-8, 24)
    ax.grid(axis="y", visible=False)
    ax.set_xlabel("Change from Y1 to Y2 (log points x 100; roughly equal to % change)")
    header(fig, "Identified customers ordered less often; growth came from unidentified buyers",
           "Y1 = Dec 2009 - Nov 2010, Y2 = Dec 2010 - Nov 2011. The three drivers add up to the "
                 "identified-customer change (log scale).")
    finish(fig, "revenue_drivers")


def cohort_heatmap() -> None:
    c = res("bq2_cohort_retention")
    c = c[(c["is_left_censored"] == 0) & (c["months_since_first"] >= 1)]
    grid = c.pivot(index="cohort_month", columns="months_since_first", values="retention_pct")
    sizes = c.groupby("cohort_month")["cohort_size"].first()
    cmap = LinearSegmentedColormap.from_list("seq_blue", SEQ_BLUE)
    fig, ax = plt.subplots(figsize=(10, 6.2))
    im = ax.imshow(grid.to_numpy(), cmap=cmap, vmin=0, vmax=40, aspect="auto")
    ax.set_xticks(range(grid.shape[1]), grid.columns)
    ax.set_yticks(range(grid.shape[0]), [f"{i}  (n={sizes[i]})" for i in grid.index], fontsize=8.5)
    ax.grid(False)
    for spine in ax.spines.values():
        spine.set_visible(False)
    for (r, k), value in np.ndenumerate(grid.to_numpy()):
        if k in (0, 2, 5, 11) and not np.isnan(value):
            ax.text(k, r, f"{value:.0f}", ha="center", va="center", fontsize=7.5,
                    color="white" if value >= 25 else INK)
    ax.set_xlabel("Months since first order (cells with values: months 1, 3, 6 and 12)")
    ax.set_ylabel("Acquisition cohort (month of first order)")
    bar = fig.colorbar(im, ax=ax, fraction=0.03, pad=0.02, format=PercentFormatter(decimals=0))
    bar.outline.set_visible(False)
    bar.set_label("Share of cohort ordering in that month", color=INK_2)
    header(fig, "Only about one new customer in five orders again in the following month",
           "Monthly cohort retention, identified customers. December 2009 cohort excluded "
                 "(left-censored); months after Nov 2011 not observed.")
    finish(fig, "cohort_retention_heatmap")


def customer_pareto() -> None:
    p = res("bq3_customer_pareto")
    p = p[p["analysis_year"] == Y2_LABEL]
    s = res("bq3_concentration_summary")
    s = s[(s["analysis_year"] == Y2_LABEL) & (s["entity"] == "customers")].iloc[0]
    x = np.concatenate([[0], p["pct_of_customers"].to_numpy()])
    y = np.concatenate([[0], p["cum_pct_of_net_revenue"].to_numpy()])
    fig, ax = plt.subplots(figsize=(10, 5.5))
    ax.plot([0, 100], [0, 100], color=GREY, linewidth=1)
    ax.text(62, 55, "equal revenue per customer", rotation=0, fontsize=8.5, color=INK_2)
    ax.plot(x, y, color=BLUE, linewidth=2)
    for pct, col in ((1, "top_1pct_share"), (10, "top_10pct_share"), (20, "top_20pct_share")):
        val = s[col]
        ax.plot(pct, val, "o", color=BLUE, markersize=7, markeredgecolor="white", markeredgewidth=1.5)
        ax.annotate(f"Top {pct}% of customers: {val:.1f}% of revenue", (pct, val),
                    xytext=(pct + 4, val - 7), fontsize=9.5, color=INK,
                    arrowprops=dict(arrowstyle="-", color=INK_2, linewidth=0.8))
    ax.set_xlim(0, 100)
    ax.set_ylim(0, 102)
    ax.xaxis.set_major_formatter(PercentFormatter())
    ax.yaxis.set_major_formatter(PercentFormatter())
    ax.set_xlabel("Customers, ranked from largest to smallest net revenue (cumulative %)")
    ax.set_ylabel("Cumulative share of net revenue")
    header(fig, f"The top 10% of customers generate {s['top_10pct_share']:.0f}% of identified revenue",
           f"Y2 (Dec 2010 - Nov 2011), {int(s['n_entities']):,} identified customers with at least "
                 f"one order. Gini coefficient {s['gini_positive_only']:.2f}.")
    finish(fig, "customer_pareto")


def rfm_segments() -> None:
    seg = res("bq4_segment_summary")
    names = [s[2:] for s in seg["segment"]][::-1]
    cust, rev = seg["pct_customers"].to_numpy()[::-1], seg["pct_net_revenue"].to_numpy()[::-1]
    y = np.arange(len(names))
    fig, ax = plt.subplots(figsize=(10, 5.5))
    ax.barh(y + 0.19, cust, height=0.36, color=GREY, label="Share of customers")
    ax.barh(y - 0.19, rev, height=0.36, color=BLUE, label="Share of net revenue")
    for i in range(len(names)):
        ax.text(cust[i] + 0.8, y[i] + 0.19, f"{cust[i]:.1f}%", va="center", fontsize=8.5, color=INK_2)
        ax.text(rev[i] + 0.8, y[i] - 0.19, f"{rev[i]:.1f}%", va="center", fontsize=8.5, color=INK)
    ax.set_yticks(y, names)
    ax.set_xlim(0, 80)
    ax.xaxis.set_major_formatter(PercentFormatter())
    ax.grid(axis="y", visible=False)
    ax.legend(loc="lower right")
    champ = seg.iloc[0]
    header(fig, f"Champions are {champ['pct_customers']:.0f}% of customers but "
                 f"{champ['pct_net_revenue']:.0f}% of net revenue",
           "RFM segments of 5,868 identified customers, full history (Dec 2009 - 9 Dec 2011), "
                 "snapshot 10 Dec 2011.")
    finish(fig, "rfm_segments")


def cancellations() -> None:
    m = res("bq5_monthly")
    m = m[m["is_partial_month"] == 0]
    s = res("bq5_summary").set_index("analysis_year")
    x = np.arange(len(m))
    fig, ax = plt.subplots(figsize=(10, 5.5))
    ax.plot(x, m["cancellation_rate_pct"], color=ORANGE, linewidth=2, label="All cancellations and credits")
    ax.plot(x, m["merch_cancellation_rate_pct"], color=BLUE, linewidth=2, label="Merchandise only")
    ax.axvline(11.5, color=GRID, linewidth=1)
    for period, x0 in ((Y1_LABEL, 0), (Y2_LABEL, 12)):
        ax.text(x0 + 0.2, 10.4, f"{period[:2]}: {s.loc[period, 'cancellation_rate_pct']:.2f}% all, "
                f"{s.loc[period, 'merch_cancellation_rate_pct']:.2f}% merchandise",
                fontsize=9, color=INK)
    ticks = [i for i in x if i % 3 == 0]
    ax.set_xticks(ticks, [m["year_month"].iloc[i] for i in ticks])
    ax.set_ylim(0, 11)
    ax.yaxis.set_major_formatter(PercentFormatter(decimals=0))
    ax.set_ylabel("Cancelled value as % of gross sales in the month")
    ax.legend(loc="upper right", bbox_to_anchor=(1, 0.9))
    header(fig, "Cancellations fell through fewer manual credits; merchandise held at about 2.5%",
           "Monthly cancellation rate, Dec 2009 - Nov 2011. Cancellations are dated when issued, "
                 "not when the original sale was made.")
    finish(fig, "cancellation_rate")


def market_retention() -> None:
    reg = res("bq6_region_summary")
    cty = res("bq6_country_summary")
    test = res("bq6_retention_test").iloc[0]
    rows = [("United Kingdom", reg.set_index("region").loc["United Kingdom"])]
    for r in ("EU (2011 members)", "Other Europe", "Rest of world"):
        rows.append((r, reg.set_index("region").loc[r]))
    for c in cty[(cty["customers_y1"] >= 30) & (cty["country"] != "United Kingdom")]["country"]:
        rows.append((f"  {c}", cty.set_index("country").loc[c]))
    labels = [f"{name}  (n={int(r['customers_y1'])})" for name, r in rows][::-1]
    pct = np.array([r["retention_pct"] for _, r in rows])[::-1]
    lo = np.array([r["retention_ci95_low"] for _, r in rows])[::-1]
    hi = np.array([r["retention_ci95_high"] for _, r in rows])[::-1]
    fig, ax = plt.subplots(figsize=(10, 5.5))
    y = np.arange(len(labels))
    ax.hlines(y, lo, hi, color=BLUE, linewidth=2)
    ax.plot(pct, y, "o", color=BLUE, markersize=8, markeredgecolor="white", markeredgewidth=1.5)
    for i in range(len(y)):
        ax.text(hi[i] + 1, y[i], f"{pct[i]:.1f}%", va="center", fontsize=9, color=INK)
    uk = rows[0][1]["retention_pct"]
    ax.axvline(uk, color=GREY, linewidth=1)
    ax.set_yticks(y, labels)
    ax.set_xlim(0, 105)
    ax.xaxis.set_major_formatter(PercentFormatter())
    ax.grid(axis="y", visible=False)
    ax.set_xlabel("Share of Y1 customers who ordered again in Y2 (dot) with 95% Wilson interval (line)")
    header(fig, "International customers were retained more often than UK customers",
           f"Non-UK {test['intl_retention_pct']:.1f}% vs UK {test['uk_retention_pct']:.1f}%: "
                 f"difference {test['difference_pct_points']:+.1f} pp (95% CI {test['difference_ci95_low']:.1f} "
                 f"to {test['difference_ci95_high']:.1f}). Countries shown only if n >= 30.")
    finish(fig, "market_retention")


def cleaning_audit() -> None:
    a = res("cleaning_audit").dropna(subset=["rows_removed"])
    labels = [r.split(" ", 1)[1] for r in a["rule"]][::-1]
    rows = a["rows_removed"].to_numpy()[::-1]
    fig, ax = plt.subplots(figsize=(10, 5.5))
    ax.barh(labels, rows, color=BLUE, height=0.5)
    for i, v in enumerate(rows):
        ax.text(v + 250, i, f"{int(v):,}", va="center", fontsize=9, color=INK)
    ax.set_xlim(0, 26000)
    ax.xaxis.set_major_formatter(FuncFormatter(lambda v, _p: f"{v:,.0f}"))
    ax.grid(axis="y", visible=False)
    ax.set_xlabel("Raw rows removed by the rule")
    final = res("cleaning_audit").iloc[-1]
    header(fig, "Most removed rows were a 9-day period stored in both workbook sheets",
           f"Cleaning audit: 1,067,371 raw rows -> {int(final['rows_remaining']):,} clean rows. "
                 "Rules applied in order; each row is counted once, under its first matching rule.")
    finish(fig, "cleaning_audit")


# --------------------------------------------------------------------------------------
def kpi_summary() -> None:
    """One-page static executive dashboard."""
    t = res("bq1_period_totals").set_index("analysis_year")
    dd = res("bq1_driver_decomposition").set_index("sort_order")
    ret = res("bq2_retention_summary").set_index(["metric", "population"])
    conc = res("bq3_concentration_summary")
    conc = conc[(conc["analysis_year"] == Y2_LABEL) & (conc["entity"] == "customers")].iloc[0]
    canc = res("bq5_summary").set_index("analysis_year")
    seg = res("bq4_segment_summary").set_index("segment")
    reg = res("bq6_region_summary").set_index("region")

    retention = ret.loc[("Y1 -> Y2 customer retention", "customers active in Y1 (Dec 2009 - Nov 2010)"), "value_pct"]
    nrr = ret.loc[("Net revenue retention Y1 -> Y2 (Y2 revenue of Y1 customers / their Y1 revenue)",
                   "customers active in Y1"), "value_pct"]
    tiles = [
        ("Net revenue, Y2", f"£{t.loc[Y2_LABEL, 'net_revenue'] / 1e6:.2f}M",
         f"{dd.loc[1, 'pct_change']:+.1f}% vs Y1"),
        ("Active customers, Y2", f"{int(t.loc[Y2_LABEL, 'active_customers']):,}",
         f"{dd.loc[4, 'pct_change']:+.1f}% vs Y1"),
        ("Y1 customers retained in Y2", f"{retention:.1f}%",
         f"net revenue retention {nrr:.1f}%"),
        ("Top-10% customer revenue share", f"{conc['top_10pct_share']:.1f}%",
         f"top 1%: {conc['top_1pct_share']:.1f}%"),
        ("Merch. cancellation rate, Y2", f"{canc.loc[Y2_LABEL, 'merch_cancellation_rate_pct']:.2f}%",
         f"all credits: {canc.loc[Y2_LABEL, 'cancellation_rate_pct']:.2f}%"),
        ("No customer ID, Y2 revenue", f"{t.loc[Y2_LABEL, 'pct_revenue_unidentified']:.1f}%",
         f"Y1: {t.loc[Y1_LABEL, 'pct_revenue_unidentified']:.1f}%"),
    ]
    fig = plt.figure(figsize=(14, 9.2))
    fig.text(0.02, 0.965, "Online retailer: customer retention and revenue concentration, Dec 2009 - Dec 2011",
             fontsize=16, fontweight="bold", color=INK)
    fig.text(0.02, 0.937, "Executive summary. Y1 = Dec 2009 - Nov 2010, Y2 = Dec 2010 - Nov 2011. "
             "Simulated business scenario on a public dataset.", fontsize=10, color=INK_2)
    for i, (label, value, note) in enumerate(tiles):
        x0 = 0.02 + i * 0.163
        box = fig.add_axes((x0, 0.775, 0.15, 0.13))
        box.set_xticks([]), box.set_yticks([]), box.grid(False)
        box.set_facecolor("#f5f7fa")
        for spine in box.spines.values():
            spine.set_visible(False)
        box.text(0.07, 0.78, label, fontsize=8.8, color=INK_2, transform=box.transAxes)
        box.text(0.07, 0.38, value, fontsize=19, fontweight="bold", color=INK, transform=box.transAxes)
        box.text(0.07, 0.12, note, fontsize=8.5, color=INK_2, transform=box.transAxes)

    # Panel 1: monthly revenue
    m = res("bq1_monthly")
    m = m[m["is_partial_month"] == 0]
    ax1 = fig.add_axes((0.06, 0.43, 0.42, 0.27))
    colours = [GREY if ym < "2010-12" else BLUE for ym in m["year_month"]]
    ax1.bar(range(len(m)), m["net_revenue"], color=colours, width=0.7)
    ticks = list(range(0, len(m), 3))
    ax1.set_xticks(ticks, [m["year_month"].iloc[i] for i in ticks], fontsize=8)
    ax1.yaxis.set_major_formatter(FuncFormatter(gbp_k))
    ax1.grid(axis="x", visible=False)
    ax1.set_title("Monthly net revenue: flat year on year, peak Sep-Nov", fontsize=11)
    ax1.text(0.01, 0.92, "grey = Y1, blue = Y2", transform=ax1.transAxes, fontsize=8, color=INK_2)

    # Panel 2: Pareto
    p = res("bq3_customer_pareto")
    p = p[p["analysis_year"] == Y2_LABEL]
    ax2 = fig.add_axes((0.56, 0.43, 0.41, 0.27))
    ax2.plot([0, 100], [0, 100], color=GREY, linewidth=1)
    ax2.plot(np.r_[0, p["pct_of_customers"]], np.r_[0, p["cum_pct_of_net_revenue"]], color=BLUE, linewidth=2)
    ax2.plot(10, conc["top_10pct_share"], "o", color=BLUE, markeredgecolor="white", markersize=7)
    ax2.annotate(f"top 10% = {conc['top_10pct_share']:.1f}%", (10, conc["top_10pct_share"]),
                 xytext=(16, conc["top_10pct_share"] - 12), fontsize=9,
                 arrowprops=dict(arrowstyle="-", color=INK_2, linewidth=0.8))
    ax2.set_xlim(0, 100), ax2.set_ylim(0, 102)
    ax2.xaxis.set_major_formatter(PercentFormatter()), ax2.yaxis.set_major_formatter(PercentFormatter())
    ax2.set_xlabel("Customers ranked by Y2 net revenue", fontsize=8.5)
    ax2.set_title("Revenue concentration (Y2 customers)", fontsize=11)

    # Panel 3: RFM
    ax3 = fig.add_axes((0.14, 0.07, 0.34, 0.27))
    names = [s[2:] for s in seg.index][::-1]
    yy = np.arange(len(names))
    ax3.barh(yy + 0.19, seg["pct_customers"].to_numpy()[::-1], height=0.36, color=GREY, label="% of customers")
    ax3.barh(yy - 0.19, seg["pct_net_revenue"].to_numpy()[::-1], height=0.36, color=BLUE, label="% of net revenue")
    ax3.set_yticks(yy, names, fontsize=8.5)
    ax3.xaxis.set_major_formatter(PercentFormatter())
    ax3.grid(axis="y", visible=False)
    ax3.legend(loc="lower right", fontsize=8)
    at_risk = seg.loc["5 At risk"]
    ax3.set_title(f"RFM segments: 'At risk' holds £{at_risk['net_revenue'] / 1e6:.2f}M of past revenue",
                  fontsize=11)

    # Panel 4: markets
    ax4 = fig.add_axes((0.62, 0.07, 0.35, 0.27))
    regions = ["United Kingdom", "EU (2011 members)", "Other Europe", "Rest of world"]
    share = [reg.loc[r, "pct_of_net_revenue_y2"] for r in regions][::-1]
    yy = np.arange(len(regions))
    ax4.barh(yy, share, color=BLUE, height=0.5)
    for i, r in enumerate(regions[::-1]):
        ax4.text(share[i] + 1.5, i, f"{share[i]:.1f}% of revenue | retention {reg.loc[r, 'retention_pct']:.0f}%",
                 va="center", fontsize=8.5)
    ax4.set_yticks(yy, regions[::-1], fontsize=8.5)
    ax4.set_xlim(0, 160)
    ax4.set_xticks([0, 25, 50, 75, 100])
    ax4.xaxis.set_major_formatter(PercentFormatter())
    ax4.grid(axis="y", visible=False)
    ax4.set_title("Markets: UK dominates revenue (Y2)", fontsize=11)
    finish(fig, "kpi_summary")


def main() -> None:
    monthly_revenue()
    revenue_drivers()
    cohort_heatmap()
    customer_pareto()
    rfm_segments()
    cancellations()
    market_retention()
    cleaning_audit()
    kpi_summary()


if __name__ == "__main__":
    main()
