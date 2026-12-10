<div class="titleblock">
<h1>Customer Retention and Revenue Concentration at a UK Online Retailer</h1>
<p><strong>An SQL-based analysis of two years of invoice-line data (Online Retail II)</strong></p>
<p>Author: Omarrrrs</p>
<p>December 2026</p>
<p><em>Independent portfolio project - simulated business scenario on public data. No organisation commissioned this work, and the retailer behind the data is anonymous.</em></p>
</div>

<div class="newpage"></div>

## Executive summary

**Scenario.** An e-commerce and CRM team at a UK giftware retailer, many of whose customers are wholesalers, wants to know why revenue moved, how many new customers return, how dependent revenue is on a few accounts, and where cancellations come from. The scenario is formulated independently on a public dataset (Chen, 2012); it is not a real engagement. The whole analysis is built in SQL (SQLite) on 1,067,371 invoice lines from 1 December 2009 to 9 December 2011, and every headline figure was re-computed independently in pandas (30 of 30 checks match).

**Key findings** (Y1 = Dec 2009 - Nov 2010, Y2 = Dec 2010 - Nov 2011):

1. **Revenue was flat among identified customers.** Net revenue grew 2.28% (GBP 9.32m to GBP 9.53m). Revenue from buyers with no Customer ID grew 22.59%, while identified-customer revenue fell 0.95%: customers +0.94%, orders per customer -4.33%, net revenue per order +2.57%. Growth came from the unidentified segment, not from deeper relationships with known customers.
2. **Most new customers do not stay.** For the January-November 2010 cohorts, 41.23% placed a second order within 90 days and 69.86% within 365 days, but only 20.21% were active in the month after their first order. Of customers active in Y1, 63.69% were active again in Y2, and Y2 revenue from Y1 customers was 80.93% of their Y1 revenue. Retained customers produced 82.47% of Y2 identified revenue.
3. **Revenue depends on a core of repeat accounts.** In Y2 the top 10% of customers generated 59.68% and the top 20% generated 73.44% of identified net revenue (Gini 0.701), above the cross-industry average top-20% share of about 67% reported by McCarthy and Winer (2019). The top 10 accounts held 16.56%. Of the Y1 top 10%, 93.66% bought again, but only 59.86% stayed in the top 10%.
4. **RFM segmentation gives a clear CRM priority list.** 1,391 Champions (23.70% of customers) generated 69.73% of identified net revenue; 711 At-risk customers (12.12%) hold 8.00% of revenue and are the first win-back target.
5. **Cancellations fell but are concentrated.** The cancellation rate fell from 5.26% to 3.56% of gross sales. Manual lines account for 42.59% of cancellation value, and the top 10% of cancelling customers account for 80.45% of identified cancellation value.
6. **International customers retain slightly better, but evidence is thin outside the UK and EU.** UK Y1 to Y2 retention was 63.26% versus 69.02% for non-UK customers (difference 5.76 percentage points, 95% CI 0.52 to 11.00; p = 0.0378). Most individual countries have fewer than 30 customers.

**Top recommendations.** (1) Run a structured second-order programme for new customers within the first 30-60 days. (2) Assign named ownership and monitoring to the Champions and top-decile accounts and run win-back outreach for At-risk customers. (3) Capture the Customer ID on every order so that the 15.37% of net revenue without an identifier can be analysed. (4) Investigate manual cancellation lines and the highest-cancelling accounts and products. All recommendations are evidence-based but unvalidated by experiment; no revenue impact is claimed.

**Main limitations.** One anonymised firm; wholesale and individual customers cannot be separated; no cost, margin, channel or reason-for-churn data; early cohorts are left-censored; most non-UK countries have few customers.

**Contents**

[TOC]

<div class="newpage"></div>

## 1. Introduction

### 1.1 Business background

The data come from a UK-based, registered, non-store online retailer that mainly sells unique all-occasion giftware; many of its customers are wholesalers (Chen, 2012). A related study of the same retailer's 2011 data describes a company of about 80 staff, established in 1981, that moved from catalogue and telephone sales to its own website and also sells through Amazon.co.uk (Chen, Sain and Guo, 2012). The retailer is not named in either source.

### 1.2 Problem statement

The commercial team sells to a large base of small and medium accounts, many of them repeat buyers, but lacks a shared view of three things: whether revenue grows because of more customers, more frequent orders or larger orders; how many new customers return and how much revenue depends on a few accounts; and how large cancellations are and where they come from. Without that view, retention and account-management effort cannot be targeted, and the revenue risk from losing a few large accounts is not measured.

### 1.3 Aim and objectives

**Aim:** give the commercial team an evidence base for retention and account-management decisions, built from the transaction history with SQL.

| # | Objective |
|---|---|
| O1 | Explain the change in net revenue between two comparable 12-month periods |
| O2 | Measure customer retention and repeat purchase by acquisition cohort |
| O3 | Quantify revenue concentration and dependency on the largest accounts |
| O4 | Segment customers for CRM action |
| O5 | Size cancellations and locate where they concentrate |
| O6 | Compare international markets with the UK |

### 1.4 Business questions

| BQ | Question |
|---|---|
| 1 | How did net revenue develop month by month, and was the change between the two 12-month periods driven by more customers, more orders per customer or more revenue per order? |
| 2 | What share of newly acquired customers buy again, how quickly, and how does retention differ by cohort? |
| 3 | How concentrated is net revenue across customers and products, and how stable is the group of largest customers? |
| 4 | Which customer segments should CRM prioritise, win back or deprioritise? |
| 5 | How large are cancellations relative to sales, and where are they concentrated? |
| 6 | How do non-UK markets compare with the UK on revenue, growth, customer value and retention? |

### 1.5 Scope

In scope: all invoice lines from 1 December 2009 to 9 December 2011, all countries. Revenue analyses include buyers without a Customer ID; customer analyses use identified customers only. The comparison periods are Y1 (December 2009 - November 2010) and Y2 (December 2010 - November 2011); December 2011 (nine days) is reported but never compared as a month. Out of scope because the data do not support them: profit and margin, marketing attribution, reasons for churn, demographics, channel performance. Predictive churn and lifetime-value models are left for future work.

## 2. Background and context

**Industry context.** Online sales were a small but growing share of retail in Great Britain over the data period: 6.2% of retail sales in 2009, 7.3% in 2010 and 8.3% in 2011 (Office for National Statistics, 2026). The series covers consumer retail in Great Britain, so it is context rather than a benchmark for this partly wholesale retailer.

**Why retention matters.** Practitioner commentary argues that acquiring customers costs more than retaining them (Gallo, 2014); this report treats that as motivation, not as evidence, and measures retention directly from the data.

**Analytical framework.** RFM (recency, frequency, monetary value) is a long-established basis for customer valuation and segmentation and is linked to customer lifetime value (Fader, Hardie and Lee, 2005). The same retailer's 2011 data were previously used for RFM segmentation with k-means and decision trees (Chen, Sain and Guo, 2012); this project instead uses transparent rule-based RFM segments built in SQL. For revenue concentration, published benchmarks put the average top-20% revenue share at about 67% across 339 non-CPG firms (McCarthy and Winer, 2019), and the mean Pareto ratio at .73 across packaged-goods categories (Kim, Singh and Winer, 2017). These give context for interpreting the retailer's Pareto curve; they are not targets.

**Business significance.** If repeat customers are the revenue base, early drop-off after a first order is the largest leak, and dependency on a few accounts is a measurable risk.

## 3. Data description and acquisition

### 3.1 Source and collection

The dataset is *Online Retail II*, donated to the UCI Machine Learning Repository (dataset 502; creator Daqing Chen; DOI 10.24432/C5CG6D) under the Creative Commons Attribution 4.0 licence (Chen, 2012; Creative Commons, n.d.). UCI describes it as real transaction data covering all transactions of a UK-based non-store online retailer between 1 December 2009 and 9 December 2011 (reading the dates as day/month/year is an inference supported by the sheet names). It is a census of that firm's transactions, not a sample. Neither UCI nor the related paper documents the extraction system, anonymisation steps or the original purpose of the file; presumably the records were created for business operations (an inference). Redistribution of a small sample with attribution is permitted by the licence; the full file is not republished in this repository, and the repository documents how to obtain it from the original source.

### 3.2 Dataset characteristics

The workbook has two sheets (Year 2009-2010: 525,461 rows; Year 2010-2011: 541,910 rows), 1,067,371 rows in total. **Each row is one invoice line** (one stock code on one invoice). There are eight source columns: invoice number (prefix `C` marks a cancellation), stock code, description, quantity, invoice date and time, unit price in GBP, customer ID, and country of residence. Customer ID is missing on 243,007 raw rows (22.77%).

### 3.3 Data dictionary summary

| Column | Meaning | Main quality concern |
|---|---|---|
| Invoice | Order or cancellation note | Mixed storage type; undocumented `A` prefix on 6 rows |
| StockCode | Product code | Non-product codes (postage, manual, fees, tests, vouchers); case variants |
| Description | Product name | 4,382 missing; several descriptions per code |
| Quantity | Units on the line | Negative on cancellations and stock adjustments |
| InvoiceDate | Date and time of invoice | Time zone undocumented; 1-9 Dec 2010 duplicated across sheets |
| Price | Unit price (GBP) | Zero price on 2,745 positive-quantity lines |
| Customer ID | Anonymised account number | Missing on 22.77% of rows |
| Country | Customer's country of residence | `Unspecified` and `European Community` are not countries |

The full dictionary is in `docs/data_dictionary.md`.

### 3.4 Representativeness, ethics and limitations

The data represent one retailer, not UK online retail in general. Customer IDs are anonymised integers; no names, addresses, e-mail or payment data are present, and this report does not describe individual accounts beyond their anonymised ID, country and value. Limitations that shape the conclusions:

- **Mixed customer types with no flag.** Wholesale and individual buyers cannot be separated, so RFM, order value and retention mix different behaviours.
- **Unidentified buyers.** Customer-level analyses cover only identified customers, a selection that may differ from guest buyers.
- **Left-censoring.** The firm traded long before December 2009, so early "new" customers may be existing ones.
- **Right-censoring.** The data end on 9 December 2011, so late cohorts have short windows.
- **No cost, channel, marketing or demographic fields.**
- **Country is residence**, which may differ from delivery location.
- **Metadata inconsistencies** on the UCI page (empty variable table, conflicting missing-value flags) and a file with 8 variables where the related paper's merchant data had 11, so that paper's results cannot be reproduced from this file.

## 4. Methodology

### 4.1 Approach and tools

All cleaning, modelling and analysis logic is SQL in SQLite; Python loads the workbook, exports results, draws charts and independently re-computes the headline numbers with pandas. Pipeline: raw landing table, then a typed staging layer that flags every rule without dropping rows, then a clean view with an audit trail, then a star schema (`fact_sales_line`, `fact_order`, `dim_customer`, `dim_product`, `dim_country`, `dim_date`), then one SQL script per business question. A clean run takes about one minute plus a one-off workbook load.

### 4.2 Data cleaning strategy

Every rule was documented with evidence, business impact, treatment and validation before it was applied (`docs/cleaning_log.md`). Rows are flagged in staging and excluded only in the clean view, so the raw data are untouched. Nine rules remove 1,038,393 of 1,067,371 rows (the exact audit is in Appendix B). Judgement calls are retained rather than deleted: exact duplicate copies within a sheet are kept as genuine basket lines (sensitivity: -0.28% of net revenue, no change in orders or customers); lines with a missing Customer ID are kept for revenue but excluded from customer analyses.

### 4.3 Metrics, populations and periods

Net revenue is the sum of quantity x price on sale and cancellation lines (merchandise, postage, manual and discount lines), so cancellations are negative. A customer is *active* in a period if they placed at least one sale invoice. Revenue analyses use all buyers; customer analyses use identified customers. Y1 and Y2 are complete 12-month periods starting in the same calendar month, so seasonality is matched. Definitions of every metric are in `docs/methodology.md`.

### 4.4 Data model and SQL techniques

Fact tables were validated to keep their grain: fact rows equal clean rows, and no fact row lacks a customer, product, country or date. Unidentified buyers join to an "unknown" customer member (key -1) so their revenue is not lost. Window functions rank customers and compute cumulative shares (`ROW_NUMBER`, `SUM OVER`), compare months (`LAG`) and score RFM (`CUME_DIST`, which gives tied values equal scores, unlike `NTILE`). Recursive CTEs generate the cohort grid.

An excerpt from `sql/12_bq3_concentration.sql` (ranking customers within each period and accumulating revenue):

```sql
CREATE TABLE tmp_customer_rank AS
SELECT analysis_year, customer_key, net_revenue, orders,
       ROW_NUMBER() OVER w                                       AS rnk,
       COUNT(*)     OVER (PARTITION BY analysis_year)            AS n_customers,
       SUM(net_revenue) OVER (PARTITION BY analysis_year)        AS total_revenue,
       SUM(net_revenue) OVER (w ROWS UNBOUNDED PRECEDING)        AS cum_revenue
FROM tmp_customer_period
WINDOW w AS (PARTITION BY analysis_year ORDER BY net_revenue DESC, customer_key);
```

### 4.5 Statistical methods

Revenue change among identified customers is decomposed as customers x orders per customer x revenue per order; taking logs makes the three effects add exactly. Cohort retention uses a full cohort-by-month grid with explicit left- and right-censoring rules. Concentration uses top-k% shares and the Gini coefficient. RFM scores R and M by quintile and F by business bands (1, 2, 3-4, 5-9, 10+ orders). Rates carry Wilson 95% intervals; the UK versus non-UK retention comparison is a pre-specified two-proportion z test, with assumptions (independent customers, at least 10 successes and failures per group, one comparison) checked.

### 4.6 Assumptions and validation strategy

Assumptions: consistent invoice time zone; a Customer ID identifies one account throughout; `C` invoices cancel or credit earlier sales although the original invoice is not referenced; postage, manual and discount lines belong to customer revenue; Y1 and Y2 are comparable. Validation has three layers: 35 SQL reconciliation checks (all pass), an independent pandas re-implementation matching 30 headline numbers, and 28 automated tests that pin every published number (Appendix C).

## 5. Exploratory data analysis

**Dataset overview.** After cleaning there are 1,038,393 lines, 48,092 invoices (39,984 sale orders and 8,108 cancellation notes) and 5,868 identified customers with at least one order. Net revenue over the full period is GBP 19,318,483.26 (GBP 9,320,662.11 in Y1 and GBP 9,533,635.06 in Y2).

![Headline indicators](../visuals/kpi_summary.png)

*Figure 1. Headline indicators from the cleaned data (source: results/ tables).*

**Distributions.** Orders are right-skewed: a typical sale order has 15 lines (median) but the 99th percentile is 198. Order value for identified customers has a median of GBP 303.84 (mean GBP 464.38); unidentified buyers show a higher mean of GBP 990.09 but a lower median of GBP 221.27, a longer tail. Net revenue per identified customer has a median of GBP 842.74 against a mean of GBP 2,798.26, which already signals concentration. Because means are inflated by a few very large accounts, the analysis reports medians alongside means.

**Temporal patterns.** Revenue is strongly seasonal, with September to November accounting for 36.1% of Y1 and 37.8% of Y2 net revenue (the Christmas trade). Monthly revenue peaked in November in both years (GBP 1,422,588.58 in November 2010 and GBP 1,479,884.13 in November 2011). By weekday, Thursday has the most sale orders (20.52% of orders); Saturday has almost none (30 orders) and Sunday has 12.18%.

![Monthly net revenue](../visuals/monthly_net_revenue.png)

*Figure 2. Monthly net revenue. December 2009 and December 2011 are partial or boundary months and are not compared.*

**Data quality versus business anomalies.** Several apparent anomalies are data issues rather than business events: 22,523 rows duplicated across the two sheets for 1-9 December 2010; fee, test and voucher lines; stock adjustments with negative quantities and zero prices. Genuine business features were kept, such as very large wholesale orders and the heavy right tail of customer revenue.

![Cleaning audit](../visuals/cleaning_audit.png)

*Figure 3. Rows and value affected by each cleaning rule.*

## 6. Business analysis and results

### 6.1 BQ1 Revenue trend and drivers

**Question and rationale.** Growth from more customers needs different action than growth from more frequent or larger orders; the Head of E-commerce and Finance need to know which applies.

**Data and approach.** Monthly aggregation of net revenue and customers; year-on-year change by calendar month (`LAG` 12); a log decomposition of identified-customer revenue; and a revenue bridge from gross merchandise sales to net revenue.

**Assumptions.** Y1 and Y2 are comparable; unidentified revenue cannot be decomposed because it has no customer key.

**Results.**

| Measure | Y1 | Y2 | Change |
|---|---|---|---|
| Net revenue, all buyers (GBP) | 9,320,662.11 | 9,533,635.06 | +2.28% |
| Net revenue, unidentified buyers (GBP) | 1,280,214.56 | 1,569,392.64 | +22.59% |
| Net revenue, identified customers (GBP) | 8,040,447.55 | 7,964,242.42 | -0.95% |
| Active customers | 4,255 | 4,295 | +0.94% |
| Orders per customer | 4.318 | 4.131 | -4.33% |
| Net revenue per order (GBP) | 437.65 | 448.89 | +2.57% |

![Revenue drivers](../visuals/revenue_drivers.png)

*Figure 4. Decomposition of the change in identified-customer revenue.*

**Interpretation.** Among identified customers, a slightly larger customer base (+0.94%) and larger orders (+2.57%) were offset by fewer orders per customer (-4.33%), leaving revenue 0.95% lower. Total growth of 2.28% therefore came from buyers without a Customer ID, whose revenue rose 22.59% (unidentified share of net revenue: 13.74% in Y1, 16.46% in Y2). Hypothesis H1 (growth driven mainly by more active customers) is not supported. The data cannot say whether the unidentified rise reflects real guest trade or a change in how orders were recorded.

**Validation.** Monthly revenue sums to the fact total; identified plus unidentified equals net revenue every month; log-point drivers add up; the bridge reconciles to net revenue in every period.

**Implications and action.** Growth is not coming from deeper engagement with known accounts. Prioritise order frequency among identified customers and fix Customer ID capture so unidentified growth can be understood.

### 6.2 BQ2 Retention

**Question and rationale.** Repeat buyers are the revenue base (BQ3); early drop-off is the largest leak, and the CRM manager needs to know when to follow up.

**Data and approach.** Identified customers' first sale invoice defines the cohort month. The matrix is built on a full cohort-by-month grid. The December 2009 cohort is excluded from acquisition metrics because it mixes long-standing customers; retention cells after November 2011 are not computed; repeat windows use only customers who could be observed for the full window.

**Results.**

| Metric | Population | Value |
|---|---|---|
| Month-1 retention | Y1 cohorts (Jan-Nov 2010), 3,301 customers | 20.21% |
| Month-6 retention | Y1 cohorts | 18.48% |
| Month-12 retention | Y1 cohorts | 18.45% |
| Repeat purchase within 90 days | Y1 cohorts | 41.23% |
| Repeat purchase within 365 days | Y1 cohorts | 69.86% |
| Y1 to Y2 customer retention | 4,255 Y1-active customers | 63.69% |
| Net revenue retention Y1 to Y2 | Y1-active customers | 80.93% |

![Cohort retention heatmap](../visuals/cohort_retention_heatmap.png)

*Figure 5. Share of each acquisition cohort active in each month after the first order.*

Retained customers (first order in Y1; 2,710 customers, 63.1% of Y2 customers) generated GBP 6,577,627.30, or 82.47% of Y2 identified net revenue, at GBP 2,427.17 per customer versus GBP 881.94 for new Y2 customers.

**Interpretation.** Month-by-month activity is low (about one in five), yet most customers eventually reorder, so purchasing is occasional rather than monthly. Hypothesis H2 (fewer than half of new customers reorder within 90 days) is supported (41.23%). The 90-day repeat rate varies by cohort from 30.15% (November 2010) to 52.57% (January 2010); the earliest cohorts are the most contaminated by existing customers (left-censoring), so their higher rates should not be read as better acquisition.

**Validation.** Cohort sizes sum to the customers first seen by November 2011; month-0 retention is 100% in every cohort; three cohort-month values match pandas.

**Implications and action.** Revenue depends on customers who stay, and new customers are worth about a third as much in their first year as retained ones. Introduce a second-order journey in the first 30-60 days. The data cannot explain why customers lapse.

### 6.3 BQ3 Concentration

**Question and rationale.** Dependency on a few accounts is a revenue risk for Finance and the Head of E-commerce.

**Data and approach.** Customers are ranked per period by net revenue with window functions; cumulative shares give the Pareto curve; the Gini coefficient is computed on positive values; the stability of the Y1 top 10% is tracked into Y2. The same is done for products.

| Period | Entity | Top 1% | Top 10% | Top 20% | Top 10 entities | Gini |
|---|---|---|---|---|---|---|
| Y1 | Customers (4,255) | 28.34% | 59.46% | 73.19% | 16.42% | 0.698 |
| Y2 | Customers (4,295) | 29.70% | 59.68% | 73.44% | 16.56% | 0.701 |
| Y2 | Products (3,797) | 17.21% | 60.32% | 77.84% | 8.09% | 0.744 |

![Customer Pareto curve](../visuals/customer_pareto.png)

*Figure 6. Cumulative share of identified net revenue by share of customers, Y1 and Y2.*

**Interpretation.** Concentration is high and stable: the top 20% of customers generate about 73% of identified revenue in both years, above the roughly 67% cross-industry average (McCarthy and Winer, 2019), so H3 (at least 70%) is supported. The top 10 accounts are 16.56% of identified revenue: material, but no single account dominates. The top group is sticky but not fixed: 93.66% of the Y1 top-10% customers (426) bought again in Y2, but only 255 (59.86%) remained in the Y2 top 10%, and their Y2 revenue was 82.71% of their Y1 revenue. Of the Y2 top 10%, 11.16% were new in Y2.

**Validation.** Top-10% and top-20% shares and the Gini match pandas. Shares are based on identified revenue only (83.66% of all Y2 net revenue).

**Implications and action.** Monitor the top decile as a group, with named ownership of the largest accounts; the risk is slow erosion within the group rather than one account leaving.

### 6.4 BQ4 RFM segmentation

**Question and rationale.** Contact budgets are finite; the CRM manager needs actionable segments.

**Approach.** Snapshot date 10 December 2011; recency in days since the last order, frequency in orders, monetary value as net revenue; R and M scored 1-5 by quintile with `CUME_DIST`, F by fixed bands because 27.5% of customers have exactly one order. Rule-based segments follow the R x F grid. RFM was chosen over clustering for transparency; segments describe past behaviour, not predicted value.

| Segment | Customers | % customers | % net revenue | Avg recency (days) | Priority |
|---|---|---|---|---|---|
| Champions | 1,391 | 23.70% | 69.73% | 20 | High |
| Loyal | 1,204 | 20.52% | 15.30% | 77 | Medium |
| New and promising | 498 | 8.49% | 1.53% | 28 | High |
| Needs attention | 424 | 7.23% | 1.34% | 107 | Medium |
| At risk | 711 | 12.12% | 8.00% | 360 | High |
| Hibernating | 681 | 11.61% | 1.80% | 316 | Low |
| Lost | 959 | 16.34% | 2.30% | 553 | Low |

![RFM segments](../visuals/rfm_segments.png)

*Figure 7. RFM segment size and revenue share.*

**Interpretation.** About a quarter of customers produce roughly 70% of revenue. The At-risk segment (average 360 days since the last order, 5.4 orders on average) is the largest recoverable value pool: its 711 customers produced 8.00% of identified revenue historically. Revenue shares are historical and say nothing about future value.

**Validation.** Segment sizes match pandas exactly; segment customers sum to the 5,868 identified customers.

**Action.** Protect Champions with named contacts rather than blanket discounts; personal win-back outreach to At-risk customers, starting with the highest M scores; a second-order journey for New and promising customers; low-cost automated contact for Hibernating and Lost customers.

### 6.5 BQ5 Cancellations

**Question and rationale.** Cancellations reduce revenue and may signal product or service problems; Finance and operations need to know where to look.

**Data and approach.** Cancellation value (minus the sum of line value on `C` invoices) divided by same-period gross sales, for all lines and for merchandise only; split by line type; concentration by customer, product and country; a traceability check against earlier purchases (cancellation invoices do not reference the original invoice).

| Period | Cancellation rate | Merchandise-only rate | Buyers with a cancellation |
|---|---|---|---|
| Y1 | 5.26% | 2.56% | 41.03% |
| Y2 | 3.56% | 2.38% | 36.09% |

![Cancellation rate](../visuals/cancellation_rate.png)

*Figure 8. Cancellation rate by period, all lines and merchandise only.*

**Results.** Across the full period, product lines make up 54.12% of cancellation value and manual lines 42.59% (postage 1.78%, discounts 1.52%). Cancellation value is concentrated: among identified cancelling customers, the top 1% account for 46.23% and the top 10% for 80.45% of cancellation value, and the median cancelling customer cancels only 2.19% of gross sales. The top 10 cancelling customers cancel 17.65% of their gross sales. Of cancelled product lines, 91.32% match an earlier purchase of the same product by the same customer (93.64% of value), which supports reading them as genuine returns or credits.

**Interpretation.** The headline fall from 5.26% to 3.56% is mostly due to fewer manual cancellations (the merchandise-only rate moved only from 2.56% to 2.38%), so the improvement is smaller than it first appears. H4 (concentration in a small share of customers) is supported. Reasons for cancellations are not recorded, so causes cannot be established.

**Validation.** Gross minus cancellations equals net revenue; the Y2 rates match pandas (3.56% and 2.38%).

**Action.** Review the manual cancellation process and the small group of heavily cancelling accounts and products before changing broad policy.

### 6.6 BQ6 International markets

**Question and rationale.** International accounts may deserve different service or acquisition effort.

**Approach.** Revenue and customer metrics by customer country and region; retention as Y1-active customers also active in Y2; Wilson 95% intervals; a pre-specified two-proportion z test of UK versus non-UK retention. Countries with fewer than 30 Y1 customers are flagged and not ranked.

| Region | Y2 net revenue share | Y2 revenue growth | Y2 customers | Net revenue per customer (GBP) | Retention (95% CI) |
|---|---|---|---|---|---|
| United Kingdom | 84.11% | +0.09% | 3,884 | 1,670.07 | 63.26% (61.74-64.76) |
| EU (2011 members) | 12.45% | +1.45% | 331 | 3,543.69 | 72.83% (67.05-77.93) |
| Rest of world | 2.21% | +202.86% | 35 | 5,733.35 | 41.46% (27.76-56.63) |
| Other Europe | 1.18% | +73.59% | 41 | 2,748.22 | 74.19% (56.75-86.30) |

![Retention by market](../visuals/market_retention.png)

*Figure 9. Y1 to Y2 retention by region with 95% confidence intervals.*

**Results and interpretation.** UK retention was 63.26% (3,925 customers) versus 69.02% for non-UK (326 customers): a difference of 5.76 percentage points (95% CI 0.52 to 11.00; z = 2.077, p = 0.0378). H5 is supported at the 5% level, but the interval's lower end is close to zero, so the difference is modest and should be treated as suggestive. Customers in the EU spend more per customer than UK customers. Most countries have very few customers (for example Netherlands: 9 customers in Y2 with GBP 30,325.95 each), so country-level growth rates such as Norway's 10,971.21% are not meaningful. Region and country comparisons are descriptive only.

**Validation.** UK and international retention and the z statistic match pandas; the two-sided p-value was computed with `statsmodels`.

**Action.** Treat the EU as a distinct high-value segment for account management; do not prioritise individual small countries without more data.

## 7. Discussion

**Interpretation.** Taken together, the findings describe a business that is flat among known customers, with a loyal core that generates most revenue and a leaky entry point. New customers' second order is the main lever (BQ2), because the Champions and Loyal segments that carry the revenue (BQ3, BQ4) are made of customers who reordered. Cancellations are a smaller but concentrated issue (BQ5), and international markets are a minor but possibly higher-value segment (BQ6).

**Alternative explanations.** The fall in orders per customer could reflect larger consolidated orders (revenue per order rose), changes in recording, or the economic environment; the data cannot separate these. The rise in unidentified revenue could reflect a change in Customer ID capture rather than more guest trade. Early-cohort retention is inflated by existing customers.

**Comparison with published work.** The top-20% share of 73.44% is somewhat above the cross-industry average of about 67% (McCarthy and Winer, 2019) and close to the packaged-goods ratio of .73 (Kim, Singh and Winer, 2017); the retailer's wholesale element is a plausible reason for high concentration but is not testable here. Chen, Sain and Guo (2012) report that the most valuable segment produced more than 60% of 2011 sales, which is broadly consistent in direction with the Champions finding, although the methods, customer definitions and period differ and the figures are not directly comparable.

**Limitations and bias.** Single firm; no wholesale flag; 15.37% of net revenue has no Customer ID; left- and right-censoring; no margin or cost data (high-revenue customers are not necessarily high-profit); associations only, so no causal claims. Keeping exact duplicate lines was a judgement call, with a sensitivity of -0.28% of net revenue. Segment and retention results describe the past, not predicted behaviour.

## 8. Recommendations

No financial benefit is claimed: the data contain no costs or experiment results, so expected benefits are directional and need testing.

| # | Recommendation | Evidence | Action | Expected benefit | Difficulty | Risks | Stakeholders | Priority | Success measure |
|---|---|---|---|---|---|---|---|---|---|
| **Short term (0-3 months)** | | | | | | | | | |
| R1 | Second-order journey for new customers | 41.23% repeat within 90 days; Y2 new customers: 2.45 orders versus 5.12 for retained | Contact new customers within 30-60 days with range reminders | Higher repeat rate (to be tested) | Low | Discount reliance; cohort differences confound before/after comparison | CRM manager | High | 90-day repeat rate by cohort |
| R2 | Win-back outreach to At-risk customers | 711 customers, 8.00% of identified revenue, 360 days average recency | Personal outreach, highest M first | Recovery of lapsing accounts (to be tested) | Low | Some accounts may be inactive for good | CRM, sales | High | Share reactivated within 90 days |
| R3 | Capture Customer ID on every order | 15.37% of net revenue unidentified, rising from 13.74% to 16.46% | Make ID capture mandatory at order entry | Customer-level view of all revenue | Medium | Checkout friction | E-commerce, Finance | High | Share of revenue unidentified |
| **Medium term (3-12 months)** | | | | | | | | | |
| R4 | Named ownership of top-decile accounts | Top 10% = 59.68% of identified revenue; only 59.86% of Y1 top-10% remain top-10% | Assign owners; quarterly review of top-decile movement | Earlier warning of erosion | Medium | Resourcing | Key-account team, Finance | High | Top-decile revenue retention |
| R5 | Investigate manual cancellations and top cancelling accounts and products | Manual lines 42.59% of cancellation value; top 10% of cancelling customers 80.45% | Review process and record cancellation reasons | Clearer causes of cancellations | Medium | Reasons may need new data capture | Finance, operations | Medium | Cancellation rate; reason coverage |
| R6 | Treat EU customers as an account-management segment | EU: GBP 3,543.69 per customer, 72.83% retention | Dedicated service tier; track separately | Better targeting (to be tested) | Medium | Small sample; EU membership changed since 2011 | E-commerce | Medium | EU retention and revenue per customer |
| **Long term (12+ months)** | | | | | | | | | |
| R7 | Add cost, channel and customer-type fields and build churn and lifetime-value models | Data cannot support profit, channel or churn-reason analysis | Extend data capture, then model | Profit-based prioritisation | High | Cost of data work | Finance, analytics | Medium | Margin-based segment view available |

## 9. Conclusion

**Summary.** Among identified customers, revenue did not grow between the two comparable years (-0.95%); total growth of 2.28% came from buyers with no Customer ID. Retention is a story of occasional rather than monthly buying: 41.23% reorder within 90 days and 69.86% within a year, and retained customers generate 82.47% of identified revenue. Revenue is concentrated (top 20% = 73.44%) and stable as a group but changes membership. Champions carry 69.73% of revenue, and cancellations are concentrated in manual lines and a few customers. UK customers retain slightly less than international customers.

**Achievement of objectives.** O1 to O6 were each answered, with limits stated: why customers lapse, margin and channel effects cannot be established from this data. All figures were reconciled in SQL and independently verified in pandas.

**Future work.** Add survival or lifetime-value models once cost and customer-type data exist; test the second-order journey with a controlled experiment; port the pipeline to PostgreSQL; investigate the rise in unidentified revenue with the data owner.

## References

Chen, D. (2012) *Online Retail II* [Dataset]. UCI Machine Learning Repository. Available at: https://doi.org/10.24432/C5CG6D (Accessed: 10 December 2026).

Chen, D., Sain, S.L. and Guo, K. (2012) 'Data mining for the online retail industry: A case study of RFM model-based customer segmentation using data mining', *Journal of Database Marketing & Customer Strategy Management*, 19(3), pp. 197-208. Available at: https://doi.org/10.1057/dbm.2012.17.

Creative Commons (n.d.) *Attribution 4.0 International (CC BY 4.0)*. Available at: https://creativecommons.org/licenses/by/4.0/ (Accessed: 10 December 2026).

Fader, P.S., Hardie, B.G.S. and Lee, K.L. (2005) 'RFM and CLV: Using iso-value curves for customer base analysis', *Journal of Marketing Research*, 42(4), pp. 415-430. Available at: https://doi.org/10.1509/jmkr.2005.42.4.415.

Gallo, A. (2014) 'The value of keeping the right customers', *Harvard Business Review*, 29 October. Available at: https://hbr.org/2014/10/the-value-of-keeping-the-right-customers (Accessed: 10 December 2026).

Kim, B.J., Singh, V. and Winer, R.S. (2017) 'The Pareto rule for frequently purchased packaged goods: an empirical generalization', *Marketing Letters*, 28(4), pp. 491-507. Available at: https://doi.org/10.1007/s11002-017-9442-5.

McCarthy, D.M. and Winer, R.S. (2019) 'The Pareto rule in marketing revisited: is it 80/20 or 70/20?', *Marketing Letters*, 30(2), pp. 139-150. Available at: https://doi.org/10.1007/s11002-019-09490-y.

Office for National Statistics (2026) *Internet sales as a percentage of total retail sales (ratio) (%), time series J4MC, dataset DRSI*. Released 20 November 2026. Available at: https://www.ons.gov.uk/businessindustryandtrade/retailindustry/timeseries/j4mc/drsi (Accessed: 10 December 2026).

Data attribution: Chen, D. (2012) Online Retail II, UCI Machine Learning Repository, licensed under CC BY 4.0. Cleaned and transformed for this analysis. Not endorsed by the creator or by the UCI Machine Learning Repository.

<div class="newpage"></div>

## Appendix A. Data dictionary and model summary

Source columns are summarised in Section 3.3; the complete dictionary is `docs/data_dictionary.md`. The analytical model:

| Table | Grain | Rows |
|---|---|---|
| fact_sales_line | one clean invoice line | 1,038,393 |
| fact_order | one invoice (sale order or cancellation note) | 48,092 |
| fact_order (sale orders) | one sale invoice | 39,984 |
| fact_order (cancellation notes) | one C invoice | 8,108 |
| dim_customer | one identified customer, plus one unknown member (-1) | 5,922 |
| dim_product | one normalised stock code | 4,743 |
| dim_country | one country name as recorded | 43 |
| dim_date | one calendar day, 2009-12-01 to 2011-12-31 | 761 |

## Appendix B. Cleaning audit

Rules are applied in order; rows removed counts only rows not already removed by an earlier rule. Value is in GBP.

| Rule | rows_removed | value_removed | rows_removed_with_customer_id | rows_remaining | value_remaining |
|---|---|---|---|---|---|
| R00 raw rows loaded |  |  |  | 1,067,371 | 19,287,250.57 |
| R01 sheet-overlap duplicate | 22,523 | 377,488.45 | 14,803 | 1,044,848 | 18,909,762.12 |
| R02 bad-debt adjustment (A invoice) | 6 | -147,614.08 | 0 | 1,044,842 | 19,057,376.20 |
| R03 stock adjustment (negative quantity, not a cancellation) | 3,393 | 0.00 | 0 | 1,041,449 | 19,057,376.20 |
| R04 zero unit price | 2,631 | 0.00 | 70 | 1,038,818 | 19,057,376.20 |
| R05 fees and financial charges | 152 | -264,936.18 | 53 | 1,038,666 | 19,322,312.38 |
| R06 internal adjustments, samples and tests | 186 | 1,768.94 | 78 | 1,038,480 | 19,320,543.44 |
| R07 gift vouchers | 78 | 1,686.61 | 0 | 1,038,402 | 19,318,856.83 |
| R08 cancellation with positive quantity | 1 | 373.57 | 0 | 1,038,401 | 19,318,483.26 |
| R09 order-entry error pair | 8 | 0.00 | 8 | 1,038,393 | 19,318,483.26 |

Retained but flagged: 11,801 exact duplicate copies kept as genuine basket lines (sensitivity -0.281% of net revenue); 229,041 lines with no Customer ID (15.375% of net value) kept for revenue and excluded from customer analyses; 816 lines with country `Unspecified` or `European Community`; 5,336 postage, manual and discount lines kept as customer-facing revenue.

## Appendix C. Validation summary

All 35 SQL reconciliation checks pass (20 model checks, 15 analysis checks). Independent pandas cross-check (tolerance: rounding of the exported value):

| Metric | SQL | pandas | Match |
|---|---|---|---|
| clean rows | 1038393 | 1038393.0 | yes |
| net revenue, all data (GBP) | 19318483.26 | 19318483.257 | yes |
| net revenue Y1 (GBP) | 9320662.11 | 9320662.114 | yes |
| net revenue Y2 (GBP) | 9533635.06 | 9533635.063 | yes |
| sale invoices, all data | 39984 | 39984.0 | yes |
| identified customers with >= 1 order | 5868 | 5868.0 | yes |
| identified customers, any clean line | 5921.0 | 5921.0 | yes |
| net revenue 2010-11 (GBP) | 1422588.58 | 1422588.582 | yes |
| net revenue 2011-04 (GBP) | 493546.14 | 493546.141 | yes |
| net revenue 2011-11 (GBP) | 1479884.13 | 1479884.13 | yes |
| month-1 retention, cohort 2010-01 (%) | 21.41 | 21.409214 | yes |
| month-1 retention, cohort 2010-06 (%) | 17.41 | 17.407407 | yes |
| month-1 retention, cohort 2011-03 (%) | 18.44 | 18.435754 | yes |
| Y1 -> Y2 customer retention (%) | 63.69 | 63.689777 | yes |
| top 10% customers share of Y2 identified revenue (%) | 59.68 | 59.676836 | yes |
| top 20% customers share of Y2 identified revenue (%) | 73.44 | 73.440644 | yes |
| Gini, Y2 customers with positive revenue | 0.701 | 0.701445 | yes |
| cancellation rate Y2 (% of gross sales) | 3.56 | 3.564522 | yes |
| merchandise cancellation rate Y2 (%) | 2.38 | 2.383846 | yes |
| RFM segment size: 1 Champions | 1391 | 1391.0 | yes |
| RFM segment size: 2 Loyal | 1204 | 1204.0 | yes |
| RFM segment size: 3 New and promising | 498 | 498.0 | yes |
| RFM segment size: 4 Needs attention | 424 | 424.0 | yes |
| RFM segment size: 5 At risk | 711 | 711.0 | yes |
| RFM segment size: 6 Hibernating | 681 | 681.0 | yes |
| RFM segment size: 7 Lost | 959 | 959.0 | yes |
| RFM Champions share of identified net revenue (%) | 69.73 | 69.733446 | yes |
| UK Y1 -> Y2 retention (%) | 63.26 | 63.261146 | yes |
| international Y1 -> Y2 retention (%) | 69.02 | 69.018405 | yes |
| UK vs international retention z statistic | 2.077 | 2.077221 | yes |
| UK vs international retention two-sided p-value |  | 0.037781 | pandas only |

The two-sided p-value for UK versus international retention (0.0378) was computed in Python only. Agreement shows the SQL implements the documented definitions; it does not prove the definitions are the right business choices.
