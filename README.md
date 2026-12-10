# Online Retail II: Customer Retention and Revenue Concentration in SQL

A SQL-first customer analytics project: a documented cleaning pipeline, a star schema and six business questions on retention, revenue dependency, segmentation, cancellations and international markets, all cross-validated in pandas.

> **Scenario note.** The business scenario is independently formulated on a public dataset. No organisation commissioned this work, and the retailer behind the data is anonymised and unnamed.

## At a glance

| | |
|---|---|
| **Business problem** | A UK online giftware retailer's commercial team needs to know how dependent revenue is on a small group of repeat customers, how well new customers are retained, and where to focus CRM effort. |
| **Tools** | SQL on SQLite (all cleaning, modelling and analysis logic lives in `sql/`); Python for loading the workbook, running the scripts, charts and independent cross-validation; pytest. |
| **Dataset** | Online Retail II, UCI Machine Learning Repository: 1,067,371 invoice lines, 1 Dec 2009 to 9 Dec 2011, licensed CC BY 4.0. |
| **Top recommendation** | Protect the 1,391 Champions (23.7% of identified customers, 69.73% of identified net revenue) with named-account contact rather than blanket discounts, and run a personal win-back programme for the 711 At risk customers. |

**Key findings** (all figures from `results/*.csv`; analysis years run December to November because the data ends on 9 December 2011)

- **Flat year on year.** Net revenue was GBP 9,533,635 in Y2 (Dec 2010 to Nov 2011) against GBP 9,320,662 in Y1, a change of +2.28%. For identified customers revenue fell 0.95%, as orders per customer dropped 4.33% while customer count rose 0.94%.
- **Retention is the revenue base.** 63.69% of Y1 customers bought again in Y2, and those retained customers produced 82.47% of Y2 identified net revenue. Net revenue retention (Y2 revenue of Y1 customers over their Y1 revenue) was 80.93%.
- **Revenue is concentrated.** The top 10% of customers generated 59.68% of Y2 identified net revenue and the top 20% generated 73.44% (Gini 0.701).
- **Segments differ sharply.** RFM Champions are 23.7% of customers and 69.73% of identified net revenue; the Lost segment is 16.34% of customers and 2.3% of revenue.
- **Cancellations fell.** Cancelled value was 5.26% of gross sales in Y1 and 3.56% in Y2, with 36.09% of identified buyers cancelling at least once in Y2.

![KPI summary](visuals/kpi_summary.png)

## Business problem and objectives

The retailer sells mainly all-occasion giftware and many customers are wholesalers (UCI description). The commercial team (Head of E-commerce, CRM and retention manager, Finance) wants evidence for three decisions: where to spend retention effort, how exposed revenue is to losing a few accounts, and whether returns and cancellations or particular markets need attention.

Objectives:

1. Build a defensible, reproducible definition of net revenue from raw invoice lines, with every cleaning step audited.
2. Answer six business questions with SQL, stating the denominator and limitation of each metric.
3. Verify the headline numbers independently in pandas and in automated tests.

Not answerable from this data, and not attempted: profit or margin (no cost data), marketing attribution, reasons for churn, customer demographics. Full detail: [docs/business_understanding.md](docs/business_understanding.md).

## Business questions

| # | Question | SQL script |
|---|---|---|
| BQ1 | How did net revenue develop, and is growth driven by more customers, more orders per customer or larger orders? | `sql/10_bq1_revenue_trend.sql` |
| BQ2 | What share of new customers buy again, and how does retention differ by acquisition cohort? | `sql/11_bq2_retention.sql` |
| BQ3 | How concentrated is revenue across customers and products? | `sql/12_bq3_concentration.sql` |
| BQ4 | Which RFM segments should CRM prioritise, win back or deprioritise? | `sql/13_bq4_rfm_segmentation.sql` |
| BQ5 | How large are cancellations, and where are they concentrated? | `sql/14_bq5_cancellations.sql` |
| BQ6 | How do international markets compare with the UK on revenue and retention? | `sql/15_bq6_international.sql` |

## Data and source

- **Dataset:** Chen, D. (2012) Online Retail II [Dataset]. UCI Machine Learning Repository. Available at: https://doi.org/10.24432/C5CG6D (Accessed: 10 December 2026).
- **Content:** every transaction of one UK-based, registered non-store online retailer between 1 December 2009 and 9 December 2011, one row per invoice line. The first and last months are partial.
- **Licence:** CC BY 4.0. Redistribution is permitted with attribution; changes made here (cleaning and transformation) are described in [docs/cleaning_log.md](docs/cleaning_log.md). This project is not endorsed by the dataset creator or by UCI.
- **Not committed:** the 45 MB source file is gitignored. Download it with `python scripts/download_data.py` (SHA-256 verified). A 1,000-row random extract is included in `data/sample/`. See [data/README.md](data/README.md) and [docs/data_provenance.md](docs/data_provenance.md) for what is verified, assumed and unknown.

## The SQL pipeline

Scripts run in numeric order through `src/run_sql.py`; each opens with its business question and definitions.

| Script | Purpose |
|---|---|
| `sql/00_create_raw_table.sql` | Landing table for the workbook, loaded as-is |
| `sql/01_profile_raw.sql` | Profiling: missing IDs, cancellations, duplicates, sheet overlap, stock codes |
| `sql/02_staging.sql` | Typed, standardised and flagged lines |
| `sql/03_clean.sql` | Applies the cleaning plan (rules R01 to R09) and records the audit trail |
| `sql/04_star_schema.sql` | Dimensional model for the analyses |
| `sql/05_eda_descriptive.sql` | Distributions, weekday and hour patterns, customer order counts |
| `sql/10_` to `sql/15_` | One script per business question (BQ1 to BQ6) |
| `sql/checks/01_model_reconciliation.sql`, `02_analysis_checks.sql` | Reconciliation of layers and internal consistency of results |

A representative excerpt, from the cohort retention analysis (`sql/11_bq2_retention.sql`), which keeps unobserved months out of the matrix and treats cells with no active customer as zero so averages use the right denominator:

```sql
WITH RECURSIVE k(n) AS (
    SELECT 0 UNION ALL SELECT n + 1 FROM k WHERE n < 23
),
sizes AS (
    SELECT cohort_month, MIN(cohort_index) AS cohort_index, COUNT(*) AS cohort_size
    FROM cohort GROUP BY cohort_month
),
grid AS (   -- 2011-11 has month_index 2011 * 12 + 11
    SELECT s.cohort_month, s.cohort_index, s.cohort_size, k.n AS months_since_first
    FROM sizes AS s CROSS JOIN k
    WHERE s.cohort_index + k.n <= 2011 * 12 + 11
)
```

## Methodology

- **Cleaning.** A written plan precedes every rule. Nine rules remove or reclassify lines (sheet-overlap duplicates, bad-debt adjustments, stock adjustments, zero-price lines, fees, test lines, vouchers, entry errors), taking 1,067,371 raw rows to 1,038,393 clean rows. Counts and values per rule are in `results/cleaning_audit.csv` and [docs/cleaning_log.md](docs/cleaning_log.md).
- **Net revenue** = sales plus postage and manual charges, minus cancellations. Revenue from lines without a Customer ID (15.37% of net revenue) is kept in totals but excluded from customer-level analysis.
- **Time handling.** Analysis years run December to November. The partial December 2011 is reported separately. Cohort cells that cannot be observed are excluded rather than treated as churn; the December 2009 cohort mixes long-standing customers and is excluded from acquisition-cohort summaries.
- **Modelling and methods.** Star schema; cohort retention; revenue decomposition; Pareto and Gini concentration; quintile-based RFM scoring; a two-proportion z-test with a 95% confidence interval for UK versus international retention. Details: [docs/methodology.md](docs/methodology.md).
- **Validation.** 31 headline metrics were recomputed independently in pandas; all match to within rounding (`results/validation_cross_check.csv`). pytest tests assert the data-quality rules and headline metrics. See [docs/validation.md](docs/validation.md).

## Findings in detail

### Revenue was flat, and customers were not the cause

![Monthly net revenue](visuals/monthly_net_revenue.png)

Identified-customer revenue fell 0.95% between Y1 and Y2. The decomposition shows active customers up 0.94% (4,255 to 4,295), orders per customer down 4.33% (4.318 to 4.131) and net revenue per order up 2.57% (GBP 437.65 to GBP 448.89). The overall +2.28% is helped by revenue from unidentified buyers, which rose 22.59% and cannot be analysed at customer level. Revenue is strongly seasonal: 37.8% of Y2 revenue fell in September to November.

![Revenue drivers](visuals/revenue_drivers.png)

### Retention: about one in five new customers returns the next month, and returns persist

![Cohort retention heatmap](visuals/cohort_retention_heatmap.png)

Size-weighted month-1 retention was 20.21% for the Y1 cohorts and 23.17% for the Y2 cohorts. 69.86% of Y1-cohort customers placed a repeat order within 365 days. Customers acquired in Y1 and retained into Y2 generated 82.47% of Y2 identified net revenue, at GBP 2,427 per customer against GBP 882 for customers new in Y2.

### Revenue depends on a small group of customers

![Customer Pareto](visuals/customer_pareto.png)

The top 10% of customers produced 59.68% of Y2 identified net revenue and the bottom 50% only 8.23%. The group is fairly stable: 93.66% of Y1 top-decile customers bought again in Y2 and 59.86% stayed in the top decile. Product concentration is similar (top 10% of products: 60.32%).

### Segments and actions

![RFM segments](visuals/rfm_segments.png)

| Segment | Customers | Share of identified net revenue | Suggested action |
|---|---|---|---|
| Champions | 1,391 | 69.73% | Protect with named-account contact; avoid blanket discounts |
| Loyal | 1,204 | 15.3% | Cross-sell adjacent ranges, volume-tier offers |
| At risk | 711 | 8.0% | Personal win-back, highest monetary scores first |
| Lost | 959 | 2.3% | Low-cost seasonal mailing only |

### Cancellations and markets

![Cancellation rate](visuals/cancellation_rate.png)

Cancelled value was 3.56% of gross sales in Y2 (5.26% in Y1). The cancelling population is concentrated: the top 10% of cancelling customers account for 80.45% of identified cancellation value. UK retention from Y1 to Y2 was 63.26% against 69.02% for international customers; the 5.76 percentage-point difference has a 95% confidence interval of 0.52 to 11.0 points (z = 2.077). The UK still contributed 84.11% of Y2 net revenue.

## Recommendations

Each is evidence-based but unquantified in money terms; the data holds no cost, margin or campaign-response information.

1. **Protect Champions** (short term). Assign named contacts and early access to new ranges. Evidence: 69.73% of identified revenue from 23.7% of customers, with 59.86% of top-decile customers still in the top decile a year later.
2. **Win back At risk customers** (short term). Personal outreach, highest monetary scores first. Evidence: 711 customers carry 8.0% of identified revenue at an average recency of 360 days.
3. **Run a second-order journey for new customers** (medium term). Month-1 retention is about one in five; New and promising customers (498) average 1.5 orders.
4. **Track cancellations by customer and product** (medium term). Concentration in few customers suggests account-level follow-up rather than a company-wide policy.
5. **Improve customer identification** (long term). 15.37% of net revenue has no Customer ID, which limits every customer-level metric.

## Limitations

- Single retailer and a two-year window; results do not represent UK online retail generally.
- Association only: no causal claims are made (seasonality, wholesale ordering patterns and the unobserved business context are unmodelled confounders).
- Customer-level analysis covers identified customers only; unidentified revenue behaves differently (it grew 22.59% year on year).
- The first and last months are partial, retention windows are right-censored, and the December 2009 cohort is left-censored.
- No cost or margin data, so revenue is not profit. RFM segment boundaries are quintile-based conventions, not validated optima.
- Cancellation-to-purchase matching relies on history in the file: 91.32% of cancellation lines have a prior purchase, and the unmatched share is highest in the first months of data.

## Repository structure

```text
.
├── README.md
├── LICENSE                      MIT (code); data licence in data/README.md
├── requirements.txt
├── run_all.py                   rebuilds every output
├── data/
│   ├── README.md                source, licence, how to obtain
│   └── sample/                  1,000-row random extract
├── docs/                        business understanding, provenance, dictionary, quality,
│                                cleaning log, methodology, validation
├── reports/                     final report (PDF)
├── results/                     CSV outputs backing every reported number
├── scripts/                     download_data.py, build_report_pdf.py
├── sql/                         numbered pipeline scripts and checks/
├── src/                         loader, SQL runner, pandas validation, charts, sample builder
├── tests/                       data-quality and headline-metric tests
└── visuals/                     charts used in this README and the report
```

Gitignored and created at run time: `data/raw/` (source file) and `data/interim/` (SQLite databases).

## How to reproduce

Requires Python 3.12 (SQLite ships with Python) and, for the PDF step only, Google Chrome.

```bash
python3.12 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

python scripts/download_data.py      # about 44 MB; verifies the SHA-256 checksum
python run_all.py                    # load, SQL pipeline, pandas cross-check, charts, sample, tests, PDF
```

Options: `python run_all.py --reload` re-parses the Excel workbook (several minutes), and `--skip-pdf` skips the PDF step. Each step can also be run on its own, for example `python src/run_sql.py` or `python -m pytest -q tests`. The SQL pipeline takes about a minute after the one-off load.

## Documentation and report

- Final report: [reports/final_report.pdf](reports/final_report.pdf)
- [Business understanding](docs/business_understanding.md)
- [Data provenance](docs/data_provenance.md)
- [Data dictionary](docs/data_dictionary.md)
- [Data quality report](docs/data_quality_report.md)
- [Cleaning log](docs/cleaning_log.md)
- [Methodology](docs/methodology.md)
- [Validation](docs/validation.md)

## References and acknowledgements

- Chen, D. (2012) Online Retail II [Dataset]. UCI Machine Learning Repository. Available at: https://doi.org/10.24432/C5CG6D (Accessed: 10 December 2026). Licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). The data were cleaned and transformed for this analysis. Not endorsed by the creator or by UCI.

Code is released under the MIT licence (see `LICENSE`). Author: Omarrrrs.
