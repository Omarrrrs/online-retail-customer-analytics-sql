# Data dictionary (Phase 3)

Counts come from `results/profile_columns.csv`, `results/profile_issues.csv` and
`results/model_tables.csv` (produced by `sql/01_profile_raw.sql` and `sql/05_eda_descriptive.sql`).

## 1. Source table: `raw_online_retail` (landing table, values as in the workbook)

**Grain:** one row per workbook row = one invoice line (one stock code on one invoice).
**Key:** there is no natural primary key: the same invoice can list the same stock code, quantity
and price more than once (11,812 exact duplicate copies inside the sheets, check P10), and the
two sheets share 22,523 identical rows (check P02). The landing table therefore uses the lineage
key `(source_sheet, source_row)`.
**Rows:** 1,067,371 (525,461 + 541,910).

| Column (file / UCI name) | Business meaning | Stored type | Unit | Allowed values | Missing | Examples | Analytical relevance | Known quality concerns |
|---|---|---|---|---|---|---|---|---|
| `Invoice` / InvoiceNo | Invoice number; one invoice = one order or one cancellation note | integer (98.17% of rows) or text (1.83%) | - | 6-digit number; `C` + 6 digits = cancellation; `A` + 6 digits = bad-debt adjustment | none | `489434`, `C489449`, `A506401` | Order grain, cancellation flag, frequency | Mixed storage type; UCI documents only the lower-case `c` prefix but the file uses `C`; the `A` prefix is undocumented (6 rows); 83 invoices carry two timestamps, at most 9 minutes apart (P17) |
| `StockCode` / StockCode | Product code | integer (87.35%) or text (12.65%) | - | 5 digits, optionally followed by letters (variants such as colours); also non-product codes | none | `85123A`, `22423`, `POST`, `M`, `AMAZONFEE` | Product dimension, concentration, cancellations by product | 5,305 distinct values as recorded; 174 codes appear in more than one letter case (P21); non-product codes for postage, manual entries, fees, samples, tests and vouchers (`results/profile_stock_codes.csv`) |
| `Description` / Description | Product name | text; 4 values stored as numbers | - | Free text, mostly upper case | NULL (4,382 rows, 0.41%) | `WHITE HANGING HEART T-LIGHT HOLDER` | Labels only | 1,210 codes have more than one description (P19); some leading/trailing spaces; descriptions on zero-price and adjustment rows describe stock events (e.g. damages) |
| `Quantity` / Quantity | Units on the line | integer | units | Positive on sales, negative on cancellations and stock adjustments | none | `12`, `-1`, `80995` | Units, sign of the transaction | 3,457 negative quantities without a `C` invoice (P06, stock adjustments at price 0); 15 lines with absolute quantity of 10,000 or more (P14) |
| `InvoiceDate` / InvoiceDate | Date and time of the invoice | Excel date-time, stored as ISO-8601 text `YYYY-MM-DD HH:MM:SS` | minute precision | 2009-12-01 07:45 to 2011-12-09 12:50 | none | `2010-11-25 13:42:00` | Periods, cohorts, recency, seasonality | Time zone undocumented; the 1-9 Dec 2010 window is duplicated across sheets; December 2009 and December 2011 are partial periods in different ways (data start 1 Dec, end 9 Dec) |
| `Price` / UnitPrice | Price per unit | real (99.06%) or integer (0.94%) | GBP | > 0 for sales; 0 on stock adjustments and some free items; negative only on bad-debt adjustments | none | `2.55`, `0`, `-53594.36` | Revenue = Quantity x Price | 5 negative prices (P08, `A` invoices); 2,745 zero-price lines with positive quantity (P07) |
| `Customer ID` / CustomerID | Anonymised customer account number | integer (pandas shows float64 because of the blanks) | - | 5-digit number, 12346 to 18287 | NULL (243,007 rows, 22.77%) | `13085` | Every customer-level metric | Missing on 22.77% of rows; 13 IDs appear under two countries (P16); identity of guest buyers unknown |
| `Country` / Country | Customer's country of residence | text | - | 43 values | none | `United Kingdom`, `EIRE`, `Germany` | Market analysis | `Unspecified` and `European Community` are not countries (817 rows, P15); `EIRE` = Ireland, `RSA` = South Africa; residence may differ from delivery country |

Lineage columns added at load: `source_sheet` (sheet name) and `source_row` (Excel row number).

**Sensitive data:** Customer ID is an anonymised number; no names, addresses, e-mail or payment
data are present. Country plus a large account could in principle hint at a business customer's
identity, so the report does not describe individual accounts beyond their anonymised ID, country
and value.

## 2. Analytical model (star schema, built in `sql/04_star_schema.sql`)

```
dim_date ----+
dim_customer +---< fact_sales_line (one clean invoice line) --rolled up--> fact_order (one invoice)
dim_product -+
dim_country -+
```

| Table | Grain | Rows | Primary key | Foreign keys |
|---|---|---|---|---|
| `fact_sales_line` | one clean invoice line | 1,038,393 | `line_id` (lineage to staging and raw) | `date_key`, `customer_key`, `product_key`, `country_key` |
| `fact_order` | one invoice (39,984 sale orders + 8,108 cancellation notes) | 48,092 | `invoice_no` | same keys, taken from the invoice's lines |
| `dim_customer` | one identified customer, plus one "unknown" member (`customer_key` = -1) | 5,922 | `customer_key` | - |
| `dim_product` | one normalised stock code | 4,743 | `product_key` (surrogate); `stock_code` unique | - |
| `dim_country` | one country name as recorded | 43 | `country_key` (surrogate); `country_name` unique | - |
| `dim_date` | one calendar day, 2009-12-01 to 2011-12-31 | 761 | `date_key` (YYYYMMDD) | - |

All dimension-to-fact relationships are one-to-many; every fact row joins exactly one row of each
dimension (checks C09-C12 in `results/check_model.csv`).

### Key derived columns

| Table.column | Definition | Unit / values |
|---|---|---|
| `fact_sales_line.txn_type` | `cancellation` if the invoice starts with `C`, else `sale` (after cleaning only these two remain) | text |
| `fact_sales_line.line_category` | `product` (merchandise) or a non-merchandise but customer-facing category: `postage` (POST, DOT, C2, C3), `manual` (M), `discount` (D) | text |
| `fact_sales_line.line_value` | `quantity * unit_price`; negative on cancellations | GBP |
| `fact_sales_line.is_exact_duplicate_copy` | 1 for the 2nd+ copy of a line identical on all 8 source columns (kept; sensitivity in `results/duplicate_sensitivity.csv`) | 0/1 |
| `fact_order.order_value` | sum of `line_value` on the invoice | GBP |
| `fact_order.product_value` | merchandise part of `order_value` | GBP |
| `dim_customer.primary_country` | country on most of the customer's invoices (ties: most recent) | text |
| `dim_customer.cohort_month` | month of the customer's first sale invoice in the data | `YYYY-MM` |
| `dim_customer.lifetime_orders` | number of sale invoices in the data | count |
| `dim_product.description` | most frequent description of the code on clean lines (ties: most recent) | text |
| `dim_country.country_label` / `region` | readable name (`EIRE` -> Ireland); region = United Kingdom, EU (2011 members), Other Europe, Rest of world, Unknown | text |
| `dim_date.analysis_year` | `Y1 (Dec 2009 - Nov 2010)`, `Y2 (Dec 2010 - Nov 2011)`, `Dec 2011 (partial)` | text |
| `dim_date.is_partial_month` | 1 for December 2011 (data end on the 9th) | 0/1 |

## 3. Result tables

Every `results/*.csv` file is exported from a table named `rpt_<file name>` and documented in the
header comment of the SQL script that creates it (`sql/01`-`sql/15`, `sql/checks/`). The
pandas cross-check writes `results/validation_cross_check.csv`.
