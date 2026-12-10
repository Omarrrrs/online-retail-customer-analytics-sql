# Data quality report (Phase 3: profiling)

Produced by `sql/01_profile_raw.sql` on the untouched landing table. "Value" is the signed sum
of Quantity x Price of the affected rows, in GBP. Sources: `results/profile_sheets.csv`,
`results/profile_columns.csv`, `results/profile_issues.csv`, `results/profile_stock_codes.csv`,
`results/profile_sheet_overlap.csv`, `results/profile_missing_id_by_month.csv`.

## 1. Overview

| Sheet | Rows | First invoice | Last invoice | Distinct invoices | Distinct Customer IDs |
|---|---|---|---|---|---|
| Year 2009-2010 | 525,461 | 2009-12-01 07:45 | 2010-12-09 20:01 | 28,816 | 4,383 |
| Year 2010-2011 | 541,910 | 2010-12-01 08:26 | 2011-12-09 12:50 | 25,900 | 4,372 |

Raw total: 1,067,371 rows with a signed value of GBP 19,287,250.57 (check P01).

## 2. Profiling checks

| ID | Check | Rows (or entities) | Value (GBP) | % of raw rows |
|---|---|---|---|---|
| P02 | Sheet-overlap rows (Year 2010-2011 sheet dated 1-9 Dec 2010) | 22,523 | 377,488.45 | 2.11 |
| P03 | Missing Customer ID | 243,007 | 2,638,958.18 | 22.77 |
| P04 | Cancellation lines (Invoice starts with `C`) | 19,494 | -1,526,667.86 | 1.83 |
| P05 | Bad-debt adjustment lines (Invoice starts with `A`) | 6 | -147,614.08 | 0.00 |
| P06 | Negative quantity on a non-cancellation invoice | 3,457 | 0.00 | 0.32 |
| P07 | Zero price with positive quantity | 2,745 | 0.00 | 0.26 |
| P08 | Negative price | 5 | -158,676.14 | 0.00 |
| P09 | Non-merchandise stock codes (postage, manual, fees, tests, vouchers) | 5,913 | -96,374.46 | 0.55 |
| P10 | Exact duplicate rows within a sheet (extra copies) | 11,812 | 54,228.42 | 1.11 |
| P11 | Stock codes stored in lower case | 3,472 | 57,334.95 | 0.33 |
| P12 | Missing Description | 4,382 | 0.00 | 0.41 |
| P13 | Description stored as a number | 4 | 0.00 | 0.00 |
| P14 | Lines with absolute quantity of 10,000 or more | 15 | 17,029.60 | 0.00 |
| P15 | Country `Unspecified` or `European Community` | 817 | 10,979.07 | 0.08 |
| P16 | Customer IDs linked to more than one country | 13 customers | - | - |
| P17 | Invoices with more than one timestamp | 83 invoices | - | - |
| P18 | Invoices with more than one Customer ID or Country | 0 invoices | - | - |
| P19 | Stock codes with more than one Description | 1,210 codes | - | - |
| P20 | Rows outside 07:00-20:59 | 42 | -502.30 | 0.00 |
| P21 | Stock codes written in more than one letter case | 174 codes | - | - |

Checks overlap (a row can fail several), so the rows do not add up.

## 3. Findings and interpretation: business anomaly or data error?

The test applied to every finding: *would the business recognise this row as a real event with
the stated value?* A genuine anomaly (a very large wholesale order) is kept; a recording artefact
(a row that exists twice, an accounting entry that is not a sale) is removed or isolated.

### 3.1 The two sheets overlap for nine days (data error, remove)

Sheet `Year 2009-2010` runs to 9 Dec 2010 and sheet `Year 2010-2011` starts on 1 Dec 2010. In the
window 1-9 Dec 2010 both sheets hold 22,523 rows on 1,088 invoices with the same value
(GBP 377,488.45), and every row has an identical twin in the other sheet on all eight columns
(`results/profile_sheet_overlap.csv`). This is a packaging artefact: the second sheet repeats the
start of the predecessor dataset (which begins on 01/12/2010). Keeping both copies would
double-count nine trading days. **Treatment:** drop the copy in the second sheet (rule R01).

### 3.2 Missing Customer ID (real but unattributable, keep for revenue)

22.77% of raw rows have no Customer ID. They are not random: after removing overlap,
cancellations and non-sales, the share of sales lines without an ID ranges from 14.2% (Oct 2010)
to 38.1% (Jan 2011) by month, and the share of value from 8.5% to 30.5%
(`results/profile_missing_id_by_month.csv`). The rows look like real sales (normal products,
prices and dates). Unidentified orders are fewer but larger on average than identified ones
(see EDA, `results/eda_distributions.csv`), so they are not just small guest purchases.
**Treatment:** keep them in revenue totals and trends; exclude them from customer-level metrics,
which can only be computed for identified customers; report the unidentified share alongside.

### 3.3 Cancellations (real business events, keep)

19,494 lines on `C` invoices, all with negative quantities except one (a manual line, rule R08).
Cancellations do not reference the invoice they reverse. **Treatment:** keep as negative revenue
dated on the cancellation invoice; analyse in BQ5.

### 3.4 Accounting and stock entries that are not sales (remove)

- `A` invoices (bad-debt adjustments, stock code `B`, 6 rows, GBP -147,614.08): write-offs.
- Negative quantities on normal invoices (3,457 rows): all at price 0 and without a customer;
  their descriptions are stock notes such as "damages", "damaged", "missing", "check", "thrown
  away" or blank. These are inventory adjustments, not customer returns.
- Zero-price lines (2,745): mostly without a customer and with notes such as "check", "found",
  "adjustment"; they carry no revenue.
- Fees and financial charges: `AMAZONFEE`, `BANK CHARGES`, `CRUK` (charity commission), `B`
  - costs paid by the retailer, not sales.
- Internal codes: `ADJUST`/`ADJUST2` ("Adjustment by" a staff member), `S` (samples),
  `TEST001`/`TEST002` ("This is a test product").
- Gift vouchers (`GIFT_0001_*`): sale of a payment instrument, not merchandise.

### 3.5 Non-merchandise lines that ARE customer charges (keep, label)

`POST`, `DOT` (postage on web-shop orders), `C2`/`C3` (carriage), `M` (manual lines) and `D`
(discounts) are amounts charged or credited to customers. They stay in net revenue but carry a
`line_category` so merchandise-only metrics can exclude them. `M` lines are mixed: some are
manual charges, others credits; 207 manual lines form pairs where a credit on one Customer ID is
re-billed within a day to another or no Customer ID (flag F05, net effect on identified customers
GBP -127,081.46, `results/cleaning_retained_flags.csv`).

### 3.6 Extreme quantities: separate the genuine from the erroneous

Fifteen lines have absolute quantities of 10,000 or more. Two of them are order-entry errors: a
sale of 80,995 units (GBP 168,469.60) and one of 74,215 units (GBP 77,183.60), each fully cancelled
by the same customer 12-16 minutes later. Two further pairs show the same pattern above
GBP 10,000 (a GBP 38,970 picnic-basket line reversed by a manual credit three minutes later, and
a GBP 10,953.50 manual line reversed two minutes later). Keeping these four pairs would add
GBP 295,576.70 to both gross sales and cancellations while netting to zero
(`results/cleaning_large_lines.csv` lists every extreme line and its treatment). Other large lines,
such as 9,360 units of one product for GBP 15,818.40 that were not reversed, look like genuine
wholesale orders. **Treatment:** remove only lines that are fully reversed by the same customer
within one day (rule R09, 8 lines, net value 0); keep all other large orders.

### 3.7 Exact duplicate rows within a sheet (ambiguous, keep and test sensitivity)

11,812 extra copies of rows identical on all eight columns: the same product, quantity and price
listed again on the same invoice at the same minute. A system could record a real basket this way (the same item scanned twice) or
duplicate a line in error; the data cannot tell. **Treatment:** keep (flag F01) and measure the
effect of removing them: -0.28% of net revenue, no change in orders or customers
(`results/duplicate_sensitivity.csv`). No conclusion depends on the choice.

### 3.8 Formatting and consistency issues (standardise, keep)

- Stock codes: 174 codes appear in more than one letter case (e.g. `15056bl` / `15056BL`);
  normalised to trimmed upper case.
- Descriptions: 1,210 codes have more than one description (spelling changes, trailing spaces);
  the product dimension uses the most frequent one. Four descriptions are stored as numbers.
- Invoice and stock code columns mix numeric and text storage; both are cast to text.
- Customer ID is stored as whole numbers; it only appears as float in pandas because of the blanks.
- 83 invoices have two timestamps, 80 of them within one minute and none more than 9 minutes
  apart (`results/profile_invoice_timestamps.csv`), consistent with an invoice saved across a
  minute boundary; the order uses the earliest.
- 13 customers appear under two countries; the customer dimension uses the most frequent one.
- `Unspecified` and `European Community` (817 rows) are kept and mapped to region "Unknown" and
  "EU" respectively.

### 3.9 Dates and coverage

- Data start 1 Dec 2009 07:45 and end 9 Dec 2011 12:50: December 2011 holds nine days and is
  never compared as a month. Two complete, comparable 12-month periods are used: Y1 = Dec 2009 -
  Nov 2010, Y2 = Dec 2010 - Nov 2011.
- Time of day: 42 rows fall outside 07:00-20:59; trading hours look plausible. The time zone is
  undocumented.
- Saturdays: only 30 orders on one Saturday across two years (`results/eda_weekday.csv`). The
  business appears not to trade on Saturdays; this is a business pattern, not missing data.
- Left-censoring: the firm existed long before December 2009, so a customer's first order *in the
  data* is not necessarily their first order ever (see methodology).

### 3.10 Potential leakage and referential integrity

No predictive model is built, so target leakage does not arise. Referential checks: every
invoice has one customer and one country (P18 = 0); after modelling, every fact row joins every
dimension (`results/check_model.csv`).
