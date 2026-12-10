# Data acquisition and provenance (Phase 2)

Sources were read on 10 December 2026. Each statement below is labelled:
**Verified** (read in the cited source or checked on the file), **Inference** (a reasoned
assumption, stated as such) or **Unknown** (not documented anywhere we could find).

## 1. Summary

| Item | Status | Detail |
|---|---|---|
| Dataset | Verified | Online Retail II, UCI Machine Learning Repository, dataset id 502 |
| Creator / donor | Verified | Daqing Chen (UCI page; DataCite record for DOI 10.24432/C5CG6D) |
| Publisher | Verified | UCI Machine Learning Repository (DataCite record) |
| Data owner | Verified | An anonymised UK-based, registered, non-store online retailer; not named on UCI or in Chen, Sain and Guo (2012) |
| Source URL | Verified | https://archive.ics.uci.edu/dataset/502/online+retail+ii ; file https://archive.ics.uci.edu/static/public/502/online+retail+ii.zip |
| Licence | Verified | CC BY 4.0 (stated on the UCI page). The DataCite rights list for the DOI is empty, so the licence statement rests on the UCI page |
| Redistribution | Verified | CC BY 4.0 allows sharing and adaptation for any purpose with credit, a licence link, an indication of changes and no implied endorsement |
| Real or synthetic | Verified (as stated by UCI) | "A real online retail transaction data set of two years" (UCI abstract). This cannot be checked independently |
| Period | Verified on the file | First invoice 2009-12-01 07:45, last 2011-12-09 12:50 (`results/profile_sheets.csv`). UCI writes "01/12/2009 and 09/12/2011"; reading it as day/month/year is an inference that the file confirms |
| Update frequency | Unknown | None stated. The only change recorded on UCI is a metadata edit dated 2024-01-05; the file looks like a static snapshot |
| Donated | Verified | UCI shows 20 Sep 2019 (embedded metadata 2019-09-21T00:00:00Z, a time-zone rendering difference) |
| Citation year | Verified | 2012 (UCI "YearCreated"; DataCite publicationYear), although donation was in 2019. Cited exactly as UCI and DataCite give it |

## 2. Collection methodology

- **Verified:** UCI says the file "contains all the transactions occurring" for the retailer in
  the period, so it is a census of that firm's transactions, not a sample.
- **Verified:** Chen, Sain and Guo (2012) call their source the "customer transaction dataset held
  by the merchant", with 11 variables including PostCode. The UCI file has 8 variables.
- **Inference:** the rows were created by the retailer's order and invoicing system for business
  operations; UCI states no original purpose for Online Retail II.
- **Unknown:** the extraction system (e-commerce platform or ERP), the anonymisation method for
  Customer ID, which three of the merchant's 11 variables were dropped besides PostCode and why,
  the time zone of InvoiceDate, and whether consent, ethics approval or a data-sharing agreement
  covers the public release.

## 3. What the data represent

| Aspect | Status | Detail |
|---|---|---|
| One row | Verified on the file | One invoice line: one product (stock code) on one invoice, with quantity, unit price, timestamp, customer and country |
| Population | Verified | All transactions of one UK giftware retailer. Not representative of UK online retail or of consumer e-commerce |
| Customers | Verified + inference | UCI: many customers are wholesalers. Chen, Sain and Guo (2012) infer many organisational customers from 18.3 items per transaction in 2011. The data carry no customer-type flag |
| Geography | Verified | Retailer in the UK; Country = the country where the customer resides (UCI). Chen, Sain and Guo (2012): customers across the UK and Europe |
| Currency | Verified | Unit price in pounds sterling (UCI variable description) |
| Channel | Unknown | The firm also sells via Amazon.co.uk (Chen, Sain and Guo, 2012). The file has no channel field; an `AMAZONFEE` stock code exists (36 rows, `results/profile_stock_codes.csv`), but whether marketplace orders themselves are in the file is unknown |

## 4. Structure of the delivered file (checked locally)

| Check | Result | Evidence |
|---|---|---|
| Zip size and checksum | 45,622,418 bytes, matching UCI's metadata; SHA-256 `572e3627...e67bfb` recorded at first download and verified on every load | `src/config.py`, `src/load_raw.py` |
| Workbook | `online_retail_II.xlsx`, 45,622,278 bytes, matching UCI's file size | `src/load_raw.py` |
| Sheets | `Year 2009-2010` (525,461 rows) and `Year 2010-2011` (541,910 rows) = 1,067,371 rows, matching UCI's instance count | `results/profile_sheets.csv`, `tests/test_data_quality.py` |
| Header | `Invoice, StockCode, Description, Quantity, InvoiceDate, Price, Customer ID, Country` in both sheets | `src/load_raw.py` (asserted at load) |
| Naming differences | UCI documents `InvoiceNo`, `UnitPrice`, `CustomerID`; the file uses `Invoice`, `Price`, `Customer ID`. This project uses the file's names | `docs/data_dictionary.md` |
| Sheet overlap | 1-9 Dec 2010 (22,523 rows, 1,088 invoices) appears in both sheets, row for row identical on all 8 columns | `results/profile_sheet_overlap.csv` |

UCI metadata inconsistencies (verified): the variables table on the page is empty and marks every
variable "no missing values", while the page also says "Has Missing Values? Yes"; there are typos
and an encoding error in the variable descriptions. **The data profile, not UCI's metadata, is
treated as the authority on structure.**

## 5. Related dataset and study

- **Predecessor dataset (verified):** Online Retail (UCI id 352, DOI 10.24432/C5BW33), same kind of
  retailer, 01/12/2010 to 09/12/2011, 541,909 rows. Its introductory paper is Chen, Sain and Guo
  (2012). This explains the second sheet of Online Retail II.
- **Related study (verified):** Chen, Sain and Guo (2012) segmented the retailer's 2011 UK
  customers with RFM, k-means and decision trees, identifying customers by PostCode rather than
  by a customer ID. Their figures cannot be reproduced from the UCI file, which has no PostCode.
  It is the introductory paper of dataset 352, not of dataset 502; this project cites it as the
  related study by the dataset's creator using the same retailer's data.

## 6. Known limitations and potential biases

| Limitation | Effect on this analysis | Handling |
|---|---|---|
| Single firm, partly wholesale | Findings do not generalise to UK online retail or consumer e-commerce | Stated in every conclusion |
| Mixed customer types, no flag | RFM, order value and retention mix wholesale and individual behaviour | Segment results read as behaviour groups, not customer types |
| Missing Customer ID (22.8% of raw rows) | Customer analyses cover only identified customers; unidentified buyers differ (see EDA) | Separate populations; unidentified revenue reported separately |
| Left-censoring | The firm dates from 1981; customers first seen in Dec 2009 or early 2010 may be long-standing, so early "new customer" counts are overstated | Dec 2009 cohort excluded from acquisition metrics; early-2010 cohorts flagged in interpretation |
| Right-censoring | Data end 9 Dec 2011; late cohorts have short windows | Retention cells after Nov 2011 not computed; repeat windows only for eligible customers |
| Cancellations flagged only by the `C` prefix | Other returns or credits may be hidden in manual lines | Manual lines analysed separately (`results/bq5_by_line_type.csv`) |
| No cost, margin, channel or marketing fields | Profit, attribution and channel questions out of scope | Listed as not answerable |
| Country = residence | May differ from delivery or billing location; few customers in most countries | Countries with fewer than 30 customers flagged; region-level comparison |

## 7. Suitability

The dataset suits the business problem: it holds every invoice line for two years with a
customer key, dates and values, which is what cohort retention, RFM, concentration and
cancellation analysis need. It does not support profit, attribution or causal questions, and
customer-level conclusions apply to identified customers only.

## References

See `reports/report.md` (References). Primary dataset citation:
Chen, D. (2012) *Online Retail II* [Dataset]. UCI Machine Learning Repository. Available at:
https://doi.org/10.24432/C5CG6D (Accessed: 10 December 2026).
