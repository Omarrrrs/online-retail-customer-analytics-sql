# Validation and quality assurance (Phase 9)

Three independent layers of evidence:

1. **SQL reconciliation checks** inside the pipeline (`sql/checks/`), exported to
   `results/check_model.csv` (20 checks) and `results/check_analysis.csv` (15 checks).
   All 35 pass.
2. **Cross-tool re-computation**: `src/validate_with_pandas.py` reads the untouched landing table,
   re-implements the cleaning rules and metric definitions in pandas without reusing any SQL, and
   compares 30 headline numbers with the SQL outputs (`results/validation_cross_check.csv`).
   All 30 match within rounding.
3. **Automated tests**: `tests/` (28 pytest tests) assert the data-quality rules on the database
   and pin every headline number quoted in the README and report, so a pipeline change that moves
   a published number fails the build.

## 1. Validation checklist

| Area | What was checked | Result | Evidence |
|---|---|---|---|
| Row counts | Raw rows = 1,067,371 = UCI instance count; per sheet 525,461 + 541,910 | Pass | `tests/test_data_quality.py`, `results/profile_sheets.csv` |
| Row counts across layers | staging = raw (C01); clean + excluded = staging (C03); fact lines = clean (C05); orders = distinct invoices (C07); audit trail end = fact rows (C20) | Pass | `results/check_model.csv` |
| Aggregated totals | Value reconciles raw -> staging -> clean + excluded -> fact lines -> orders (C02, C04, C06, C08); monthly revenue sums to the fact total (A01); revenue bridge = net revenue (A05); region totals = Y2 total (A14); gross - cancellations = net (A13) | Pass | `results/check_model.csv`, `results/check_analysis.csv` |
| Join cardinality | No fact row without a customer, product, country or date (C09-C12); full five-table join returns exactly the fact row count | Pass | `results/check_model.csv`, `tests/test_data_quality.py` |
| Duplicates | Dimension keys unique (C13, C14); one row per invoice in `fact_order`; overlap rows removed (C19); exact duplicate copies kept with a sensitivity test (-0.28% revenue, 0 orders, 0 customers) | Pass | `results/duplicate_sensitivity.csv` |
| Missing values | Missing Customer ID handled as a separate population; identified + unidentified = total every month (A02) | Pass | `results/check_analysis.csv` |
| Metric definitions | One definition per metric in `docs/methodology.md`; the pandas implementation built from those definitions reproduces the SQL values | Pass | `results/validation_cross_check.csv` |
| Date boundaries | All fact dates between 2009-12-01 and 2011-12-09 (C18); Y1/Y2 are complete 12-month periods; December 2011 flagged partial and excluded from comparisons; retention cells after Nov 2011 not computed | Pass | `results/check_model.csv`, `sql/11_bq2_retention.sql` |
| Filtering logic | Each cleaning rule verified on the fact table (no `A` invoices, no price <= 0, no fee/test/voucher codes, signs consistent with transaction type: C16, C17) | Pass | `tests/test_data_quality.py` |
| Units | All values in GBP; quantities in units; percentages stored as 0-100 | Pass | data dictionary |
| Denominators | Cohort averages weight by cohort size and use only observable cells; repeat rates use only customers with a full window; concentration shares divide by the same population's total; cancellation rates divide by same-period gross sales | Pass | `sql/11`-`sql/14` header comments |
| Internal consistency | Cohort sizes = customers first seen by Nov 2011 (A07); RFM customers = customers with an order (A10, A11); RFM revenue = identified buyers' revenue (A12); BQ2 and BQ3 Y2 revenue agree (A08); BQ6 Y1 base = BQ2 Y1 base (A15); log-point drivers add up (A04) | Pass | `results/check_analysis.csv` |
| Statistical assumptions | Two-proportion test: independent customers, >= 10 successes and failures per group, one pre-specified comparison; Wilson intervals for small groups; countries with n < 30 flagged | Pass (assumptions hold for UK vs non-UK) | `docs/methodology.md` section 5 |
| Reproducibility | One command (`python run_all.py`) rebuilds all outputs from the checksum-verified source; rerun from a clean state produced identical results and all tests passed | Pass | `run_all.py`, `tests/` |

## 2. Cross-tool verification (SQL vs pandas)

SQL values are the exported results (rounded); pandas values are computed independently from the
raw table. Tolerance = the rounding of the exported value (GBP: 1 penny; percentages: 0.005
percentage points; counts: exact).

| Metric | SQL | pandas | Match |
|---|---|---|---|
| clean rows | 1,038,393 | 1,038,393 | yes |
| net revenue, all data (GBP) | 19,318,483.26 | 19,318,483.257 | yes |
| net revenue Y1 (GBP) | 9,320,662.11 | 9,320,662.114 | yes |
| net revenue Y2 (GBP) | 9,533,635.06 | 9,533,635.063 | yes |
| sale invoices, all data | 39,984 | 39,984 | yes |
| identified customers with >= 1 order | 5,868 | 5,868 | yes |
| identified customers, any clean line | 5,921 | 5,921 | yes |
| net revenue 2010-11 (GBP) | 1,422,588.58 | 1,422,588.582 | yes |
| net revenue 2011-04 (GBP) | 493,546.14 | 493,546.141 | yes |
| net revenue 2011-11 (GBP) | 1,479,884.13 | 1,479,884.130 | yes |
| month-1 retention, cohort 2010-01 (%) | 21.41 | 21.4092 | yes |
| month-1 retention, cohort 2010-06 (%) | 17.41 | 17.4074 | yes |
| month-1 retention, cohort 2011-03 (%) | 18.44 | 18.4358 | yes |
| Y1 -> Y2 customer retention (%) | 63.69 | 63.6898 | yes |
| top 10% customers share of Y2 identified revenue (%) | 59.68 | 59.6768 | yes |
| top 20% customers share of Y2 identified revenue (%) | 73.44 | 73.4406 | yes |
| Gini, Y2 customers with positive revenue | 0.701 | 0.7014 | yes |
| cancellation rate Y2 (% of gross sales) | 3.56 | 3.5645 | yes |
| merchandise cancellation rate Y2 (%) | 2.38 | 2.3838 | yes |
| RFM segment size: Champions | 1,391 | 1,391 | yes |
| RFM segment size: Loyal | 1,204 | 1,204 | yes |
| RFM segment size: New and promising | 498 | 498 | yes |
| RFM segment size: Needs attention | 424 | 424 | yes |
| RFM segment size: At risk | 711 | 711 | yes |
| RFM segment size: Hibernating | 681 | 681 | yes |
| RFM segment size: Lost | 959 | 959 | yes |
| RFM Champions share of identified net revenue (%) | 69.73 | 69.7334 | yes |
| UK Y1 -> Y2 retention (%) | 63.26 | 63.2611 | yes |
| international Y1 -> Y2 retention (%) | 69.02 | 69.0184 | yes |
| UK vs international retention z statistic | 2.077 | 2.0772 | yes |
| UK vs international retention, two-sided p-value | - (not available in SQLite) | 0.0378 | pandas only |

What the cross-check does and does not prove: agreement shows that the SQL correctly implements
the documented definitions; it does not prove that the definitions themselves are the right
business choices. Those choices are argued in `docs/cleaning_log.md` and `docs/methodology.md`,
and the main judgement call (keeping exact duplicates) was tested for sensitivity.

## 3. Issues found and fixed during validation

| Issue | How it was found | Fix |
|---|---|---|
| Nine days counted twice | Profiling (sheet overlap identical row for row) | Rule R01 |
| Four large sales reversed within minutes inflated gross sales and cancellations by GBP 295,576.70 each | Review of extreme lines | Rule R09; evidence table `results/cleaning_large_lines.csv` |
| Headline cancellation rate fell from 5.26% to 3.56% but merchandise cancellations barely moved | Splitting cancellations by line type | Merchandise-only rate added to `bq5_summary` and reported alongside |
| Manual credits moved between an account and a guest invoice | Inspection of large manual lines | Flag F05; stated as a limitation of customer-level revenue |
| Pareto curve exceeded 100% before the last percentile | Test on curve monotonicity | Explained (customers with negative net revenue); test adjusted to assert the correct shape |
