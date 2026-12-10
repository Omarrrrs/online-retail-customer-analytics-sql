# Methodology

## 1. Approach

The project follows a fixed lifecycle: business understanding -> provenance -> profiling ->
cleaning plan and audit -> dimensional model -> exploratory analysis -> one analysis per business
question -> validation -> visuals -> recommendations. All cleaning, modelling and analysis logic
is SQL; Python only moves data in and out of the database, draws charts and re-computes the
headline numbers independently.

```
data/raw/online_retail_ii.zip
  -> src/load_raw.py            raw_online_retail (landing table, values unchanged)   raw.db
  -> sql/01_profile_raw.sql     profiling tables                                      warehouse.db
  -> sql/02_staging.sql         stg_lines: typed, standardised, one flag per rule (no rows dropped)
  -> sql/03_clean.sql           clean_lines (view) + audit trail
  -> sql/04_star_schema.sql     dim_date, dim_customer, dim_product, dim_country,
                                fact_sales_line, fact_order, v_order
  -> sql/checks/01_...sql       layer and join reconciliation
  -> sql/05_eda_descriptive.sql distributions, weekday/hour, orders per customer
  -> sql/10..15_bq*.sql         one script per business question
  -> sql/checks/02_...sql       cross-output consistency
  -> results/*.csv              every rpt_* table, exported by src/run_sql.py
  -> src/validate_with_pandas.py  independent re-computation -> results/validation_cross_check.csv
  -> src/make_charts.py         visuals/*.png (reads results/*.csv only)
```

## 2. Tools

| Tool | Version | Use | Why |
|---|---|---|---|
| SQLite | 3.45 (Python `sqlite3`) | All transformation and analysis | Zero-install, single-file database that any reviewer can open; supports CTEs, window functions (`ROW_NUMBER`, `LAG`, `CUME_DIST`, `SUM/COUNT OVER`) and recursive CTEs. A PostgreSQL port is listed as future work |
| Python | 3.12 | Orchestration | `openpyxl` streams the 1M-row workbook; `pandas` + `statsmodels` for the cross-check and the exact p-value; `matplotlib` for charts; `pytest` for tests |
| Headless Chrome + `markdown` | - | Report PDF | Renders `reports/report.md` to `reports/final_report.pdf` |

Run time on a laptop: about 1 minute for the SQL pipeline and a few minutes for the one-off
workbook load (cached afterwards).

## 3. Metric definitions

| Metric | Definition | Population / denominator |
|---|---|---|
| Line value | Quantity x unit price (GBP); negative on cancellations | Clean lines |
| Net revenue | Sum of line value over sale and cancellation lines: merchandise + postage + manual + discount lines | All clean lines, including buyers without a Customer ID |
| Gross sales | Sum of line value on sale invoices | Clean sale lines |
| Cancellation value | Minus the sum of line value on `C` invoices | Clean cancellation lines |
| Cancellation rate | Cancellation value / gross sales, same period and scope | Same period; "merchandise" version uses product lines only |
| Order | One sale invoice | Clean sale invoices |
| Active customer | Identified customer with at least one sale invoice in the period | Identified customers |
| Orders per customer | Orders of identified customers / active customers | Period |
| Net revenue per order | Identified customers' net revenue / their orders | Period |
| Cohort month | Month of the customer's first sale invoice in the data | Identified customers |
| Month-k retention | Share of a cohort with at least one sale invoice in calendar month cohort + k | Cohort size; only observable cells (cohort + k <= Nov 2011) |
| Repeat within N days | Second order on a later calendar day within N days of the first | Customers whose first order is at least N days before 9 Dec 2011 |
| Y1 -> Y2 retention | Customers active in Y1 who are also active in Y2 / customers active in Y1 | Customers active in Y1 |
| Net revenue retention | Y2 net revenue of Y1-active customers / their Y1 net revenue | Customers active in Y1 |
| Top k% share | Net revenue of the largest ceil(k% x n) customers / total | Identified customers with at least one order in the period, valued at period net revenue |
| Gini coefficient | Standard formula on sorted positive values: 2 sum(i x_i) / (n sum x) - (n + 1) / n | Customers (or products) with positive net revenue |

Periods: **Y1 = 1 Dec 2009 - 30 Nov 2010** and **Y2 = 1 Dec 2010 - 30 Nov 2011**. They are complete
and start in the same calendar month, so seasonality is matched. December 2011 (1-9 Dec) is
labelled partial and excluded from comparisons.

## 4. Data modelling

**Star schema.** `fact_sales_line` (grain: one clean invoice line) references four dimensions
(date, customer, product, country); `fact_order` rolls lines up to one row per invoice because
most business questions count orders, not lines. `v_order` joins `fact_order` to its dimensions
for readability.

**Keys.** `customer_key` = the source Customer ID (already an anonymised integer), with `-1` as
the "unknown customer" member so that unidentified revenue joins rather than disappears.
`product_key` and `country_key` are surrogate integers; `date_key` is `YYYYMMDD`. `invoice_no`
stays on the fact as a degenerate dimension.

**Cardinality.** Each dimension -> fact relationship is one-to-many. The checks prove that the
joins neither drop nor duplicate rows (C05: fact rows = clean rows; C09-C12: no orphan keys;
C07-C08: order rows and values reconcile with lines).

**Indexes** (`sql/04_star_schema.sql`): `(customer_key, date_key)` on the line fact and
`(customer_key, invoice_ts)` on the order fact serve the cohort, RFM and retention queries, which
group by customer and filter by period; `date_key` indexes serve the monthly trend scans;
`product_key` serves product concentration and cancellations by product; unique indexes on
dimension keys and `invoice_no` enforce the grain. `clean_lines` is a view rather than a copy to
keep the database small; the staging table is indexed on `line_id`.

## 5. Methods by business question

### BQ1 Revenue trend and drivers (`sql/10_bq1_revenue_trend.sql`)
Monthly net revenue, gross sales, cancellations, active, new and returning customers, and
year-on-year change by calendar month (`LAG(.., 12)`). Identified-customer revenue is decomposed
with the identity *revenue = customers x orders per customer x revenue per order*; taking logs
makes the three effects add up exactly: ln(R2/R1) = ln(C2/C1) + ln(F2/F1) + ln(V2/V1), reported
as log points x 100. Unidentified revenue cannot be decomposed (no customer key) and is shown
separately. A revenue bridge splits net revenue into merchandise, postage, manual/discount
lines and cancellations.

### BQ2 Retention (`sql/11_bq2_retention.sql`)
Cohort matrix built on a full grid (every cohort x every observable month, zero-filled) so that
size-weighted averages use the correct denominators. Censoring rules:
- *Left:* the firm traded long before Dec 2009, so the Dec 2009 "cohort" mixes long-standing
  customers. It is excluded from acquisition metrics. Early-2010 cohorts are also partly
  contaminated (an existing customer who did not buy in Dec 2009 appears as "new" later); this is
  stated as a limitation rather than corrected, because the data hold no earlier history.
- *Right:* retention cells after Nov 2011 are not computed; 90- and 365-day repeat rates use only
  customers whose window ends by 9 Dec 2011.
Median days to second order uses the middle value(s) of each cohort's sorted gaps.

### BQ3 Concentration (`sql/12_bq3_concentration.sql`)
Customers ranked within each period by net revenue (`ROW_NUMBER() OVER (PARTITION BY period ORDER
BY revenue DESC)`), cumulative shares with `SUM() OVER (... ROWS UNBOUNDED PRECEDING)`, Pareto
points at every percentile, Gini on positive values, and stability of the Y1 top 10% in Y2. The
same for merchandise products. Customers whose cancellations exceed their purchases in a period
have negative net revenue, so the Pareto curve rises marginally above 100% before closing at
exactly 100%.

### BQ4 RFM segmentation (`sql/13_bq4_rfm_segmentation.sql`)
Snapshot date 10 Dec 2011 (the day after the last invoice). R = days since the last sale invoice,
F = number of sale invoices, M = net revenue over the full history. R and M are scored 1-5 by
quintile using `CUME_DIST()`, so tied values always get the same score (`NTILE` would split ties
arbitrarily). F uses fixed business bands (1 | 2 | 3-4 | 5-9 | 10+ orders) because 27.5% of
customers have exactly one order, which makes frequency quintiles meaningless. Segments are rules
on the R x F grid (Champions: R>=4 and F>=4; Loyal: R>=3 and F>=3; New and promising: R>=4 and
F<=2; Needs attention: R=3 and F<=2; At risk: R<=2 and F>=3; Hibernating: R=2 and F<=2; Lost:
R=1 and F<=2). M is reported per segment and ranks customers inside a segment. RFM was chosen over
clustering because it is transparent, stable and directly actionable for CRM; the segments
describe past behaviour, not predicted future value (Fader, Hardie and Lee, 2005).

### BQ5 Cancellations (`sql/14_bq5_cancellations.sql`)
Rates for all cancellation lines and for merchandise only; split by line type; concentration
across customers (top 1%/10%); products with the largest cancelled value; countries with gross
sales of at least GBP 50,000. Because cancellation invoices do not reference the original sale,
a traceability check measures how many cancelled product lines match an earlier purchase of the
same product by the same customer.

### BQ6 International markets (`sql/15_bq6_international.sql`)
Revenue by invoice country; customer metrics by `primary_country`; regions UK / EU (2011
members) / Other Europe / Rest of world / Unknown. Retention = Y1-active customers also active in
Y2. Uncertainty: Wilson 95% intervals for each rate (better than the normal approximation for
small n); two-proportion z test with pooled variance for UK vs non-UK, and a Wald 95% interval for
the difference. Countries with fewer than 30 Y1 customers are flagged and not ranked. The exact
two-sided p-value is computed with `statsmodels` in the cross-check.

**Test assumptions:** independent customers (reasonable: one row per customer); large-sample
normal approximation (UK n = 3,925, non-UK n = 326, at least 10 successes and failures in each
group); a single pre-specified comparison (UK vs non-UK). Country-level comparisons are
descriptive only, because many small groups would invite false positives.

## 6. Assumptions

1. Invoice timestamps are in one consistent local time; the time zone is unknown.
2. A Customer ID identifies the same account throughout the two years.
3. `C` invoices are cancellations or credits of earlier sales, even though the link to the
   original invoice is not recorded.
4. Postage, carriage, manual and discount lines belong to the customer's revenue (they are
   charged or credited to the customer); fees, samples, tests and vouchers do not.
5. The two 12-month periods are comparable (same calendar months; no known change in data
   capture between them). The rise in unidentified revenue in Y2 could reflect a change in how
   orders were recorded; the data cannot tell.

## 7. Validation strategy

See `docs/validation.md`: reconciliation of every layer (raw -> staging -> clean -> facts),
cross-output consistency checks, an independent pandas implementation of the cleaning rules and
headline metrics, sensitivity analysis for duplicates, and pytest tests that fail if any headline
number quoted in the report changes.
