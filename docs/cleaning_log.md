# Cleaning plan and audit trail (Phase 4)

The plan below was written from the profiling results (`docs/data_quality_report.md`) before
any row was removed. It is implemented in `sql/02_staging.sql` (typing, standardisation, one flag
per rule, **no rows dropped**) and `sql/03_clean.sql` (the `clean_lines` view and the audit
tables). The raw landing table is never modified; every clean row keeps its `line_id`, which
traces back to the workbook sheet and row.

## 1. Cleaning plan

| # | Data issue | Evidence | Business impact if untreated | Proposed treatment | Justification | Validation method |
|---|---|---|---|---|---|---|
| R01 | 1-9 Dec 2010 stored in both sheets | 22,523 rows identical on all 8 columns in both sheets (P02) | Nine trading days double-counted: GBP 377,488.45 extra revenue in Dec 2010 | Drop the copy in sheet `Year 2010-2011` | Exact multiset match; packaging artefact | Overlap window rows = matched rows; check C19 (none left) |
| R02 | Bad-debt adjustments (`A` invoices) | 6 rows, stock code `B`, GBP -147,614.08 (P05) | Write-offs would appear as negative sales | Remove | Accounting entry, not a customer transaction | Rule count = P05; no `A` invoices in fact table (test) |
| R03 | Negative quantity without `C` | 3,457 rows, all at price 0, no customer, notes like "damages", "missing" (P06) | Units and line counts distorted; no revenue effect | Remove | Inventory adjustments, not returns | Value removed = 0; sale lines all have quantity > 0 (C16) |
| R04 | Zero unit price | 2,745 rows with positive quantity (P07), mostly without a customer | Inflates units and basket sizes; no revenue | Remove | No transaction value; stock notes ("check", "found") | Value removed = 0; no price <= 0 left (C17) |
| R05 | Fees and financial charges | `AMAZONFEE`, `BANK CHARGES`, `CRUK`, `B` (P09) | Retailer's costs would reduce customer revenue | Remove | Costs paid by the retailer, not sales | Codes absent from fact table (test) |
| R06 | Internal adjustments, samples, tests | `ADJUST`, `ADJUST2`, `S`, `TEST001`, `TEST002` | Non-customer activity in customer metrics | Remove | Not customer transactions | Codes absent from fact table (test) |
| R07 | Gift vouchers | `GIFT_0001_*` codes | Voucher sale counted as merchandise | Remove | A payment instrument; redemption is not traceable | Codes absent from fact table (test) |
| R08 | Cancellation with positive quantity | 1 manual line on a `C` invoice | Sign inconsistent with every other cancellation | Remove | Cannot be interpreted reliably; GBP 373.57 | Cancellation lines all negative (C16) |
| R09 | Order-entry error pairs | Extreme sale fully reversed by the same customer within 1 day: 4 pairs, e.g. 80,995 units cancelled 12 minutes later (`results/cleaning_large_lines.csv`) | GBP 295,576.70 added to both gross sales and cancellations; distorts product ranking and cancellation rate | Remove both sides of each pair | Net zero; the sale never happened commercially | 8 rows, net value 0 (test) |
| K1 | Missing Customer ID | 22.77% of raw rows (P03); share varies by month | Customer metrics impossible for these rows | **Keep** for revenue; exclude from customer analyses; report the share | Rows are real sales; dropping them would understate revenue by about 15% | Identified + unidentified = total each month (A02) |
| K2 | Exact duplicate rows within a sheet | 11,812 extra copies (P10) | Possible over-statement of revenue | **Keep**, flag (F01), test sensitivity | Cannot distinguish a repeated basket line from an error | Removing them changes net revenue by -0.28%, orders and customers by 0 |
| K3 | Cancellations (`C` invoices) | 19,494 lines (P04) | Gross sales overstate revenue if ignored | **Keep** as negative revenue on the cancellation date | Real business events | Gross - cancellations = net (A13) |
| K4 | Postage, carriage, manual, discount lines | `POST`, `DOT`, `C2`, `C3`, `M`, `D` | Mixed into merchandise metrics | **Keep** in net revenue, label `line_category` | Amounts charged or credited to customers | Merchandise-only metrics reported separately |
| K5 | Manual credit re-billed to another or no Customer ID | 207 lines in pairs (F05) | Moves GBP 127,081.46 out of identified customers' revenue | **Keep**, flag, state as a limitation | Total revenue unaffected; pairing is a heuristic | Flag count and value reported |
| S1 | Stock code letter case | 174 codes in two cases (P21) | Same product split into two | Standardise: trim + upper case | Same product | No lower-case codes in `dim_product` (test) |
| S2 | Several descriptions per code | 1,210 codes (P19) | Inconsistent product labels | Standardise in `dim_product`: most frequent description | Labels only; keys use the code | One row per code (C14) |
| S3 | Mixed storage types | Invoice and StockCode numeric or text | Joins and filters fail on type | Cast to text; Customer ID to integer | Identifiers, not numbers | Model checks pass |
| S4 | Two timestamps per invoice | 83 invoices, at most 9 minutes apart | Order date ambiguous | Use the earliest timestamp per invoice | Same order | `fact_order` one row per invoice (C07) |
| S5 | Customer under two countries | 13 customers (P16) | Customer counted in two markets | `primary_country` = most frequent (ties: latest) | One market per customer for BQ6 | One row per customer (C13) |
| S6 | `Unspecified` / `European Community` | 817 rows (P15) | Not countries | Keep; region "Unknown" / "EU" | Small (0.06% of value); revenue is real | Region totals = Y2 total (A14) |

### Options considered for the main decisions

| Issue | Options | Chosen | Why | Bias / sample-size effect |
|---|---|---|---|---|
| Missing Customer ID | (a) drop rows; (b) impute IDs; (c) keep, separate populations | (c) | Dropping understates revenue; imputing invents customers | Customer metrics describe identified customers only; unidentified orders are larger on average, so customer-level results may understate large one-off buying |
| Exact duplicates | (a) drop; (b) keep; (c) keep + sensitivity | (c) | Evidence is ambiguous; effect is tiny | None material (-0.28% revenue) |
| Extreme orders | (a) cap or winsorise; (b) remove all; (c) remove only reversed pairs | (c) | Large wholesale orders are the business; only reversed pairs are errors | Concentration metrics keep genuine large accounts |
| Cancellations | (a) drop; (b) match to original sales; (c) keep, date on cancellation | (c) | No reference to the original invoice; 91% can be matched to an earlier purchase of the same product by the same customer, but not to a specific invoice | Monthly cancellation rates compare with same-month sales, not the reversed sales |
| Overlap | (a) drop sheet-1 copy; (b) drop sheet-2 copy | (b) | Identical; sheet 1 is the natural home of Dec 2010 dates up to 9 Dec | None (identical rows) |

## 2. Audit trail (`results/cleaning_audit.csv`)

Rules are applied in order; a row is counted under the first rule it matches.

| Rule | Rows removed | Value removed (GBP) | Of which with Customer ID | Rows remaining | Value remaining (GBP) |
|---|---|---|---|---|---|
| R00 raw rows loaded | | | | 1,067,371 | 19,287,250.57 |
| R01 sheet-overlap duplicate | 22,523 | 377,488.45 | 14,803 | 1,044,848 | 18,909,762.12 |
| R02 bad-debt adjustment | 6 | -147,614.08 | 0 | 1,044,842 | 19,057,376.20 |
| R03 stock adjustment | 3,393 | 0.00 | 0 | 1,041,449 | 19,057,376.20 |
| R04 zero unit price | 2,631 | 0.00 | 70 | 1,038,818 | 19,057,376.20 |
| R05 fees and financial charges | 152 | -264,936.18 | 53 | 1,038,666 | 19,322,312.38 |
| R06 internal adjustments, samples, tests | 186 | 1,768.94 | 78 | 1,038,480 | 19,320,543.44 |
| R07 gift vouchers | 78 | 1,686.61 | 0 | 1,038,402 | 19,318,856.83 |
| R08 cancellation with positive quantity | 1 | 373.57 | 0 | 1,038,401 | 19,318,483.26 |
| R09 order-entry error pair | 8 | 0.00 | 8 | 1,038,393 | 19,318,483.26 |

Rows removed in total: 28,978 (2.71% of raw rows); 22,523 of them are the duplicated overlap.
Net value *rises* slightly because the removed fees and bad-debt write-offs were negative.

### Retained but flagged (`results/cleaning_retained_flags.csv`)

| Flag | Rows | Value (GBP) | % of clean net value |
|---|---|---|---|
| F01 exact duplicate copies kept as genuine basket lines | 11,801 | 54,238.16 | 0.28 |
| F02 missing Customer ID (kept for revenue, excluded from customer analyses) | 229,041 | 2,970,183.46 | 15.38 |
| F03 country `Unspecified` or `European Community` | 816 | 11,015.82 | 0.06 |
| F04 non-merchandise but customer-facing lines (postage, manual, discount) | 5,336 | 376,191.74 | 1.95 |
| F05 manual credit re-billed within 1 day to another or no Customer ID (effect on identified customers) | 207 | -127,081.46 | -0.66 |

## 3. Before and after

| Measure | Raw | Clean | Source |
|---|---|---|---|
| Rows | 1,067,371 | 1,038,393 | `cleaning_audit.csv` |
| Signed value (GBP) | 19,287,250.57 | 19,318,483.26 | `cleaning_audit.csv` |
| Distinct invoices | 53,628 (45,330 numeric + 8,298 prefixed) | 48,092 (39,984 sales + 8,108 cancellations) | `profile_columns.csv`, `model_tables.csv` |
| Distinct Customer IDs | 5,942 | 5,921 with a clean line; 5,868 with at least one sale | `profile_columns.csv`, `duplicate_sensitivity.csv`, `bq1_period_totals.csv` |
| Countries | 43 | 43 | `profile_columns.csv`, `model_tables.csv` |

The 21 Customer IDs that disappear had a single removed line each (17 internal/sample lines,
3 zero-price lines, 1 fee line). A further 53 identified customers have cancellations but no sale
in the data window; they stay in revenue totals but are excluded from order-based metrics.
