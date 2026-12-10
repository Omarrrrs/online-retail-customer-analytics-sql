# Business understanding (Phase 1)

> **Simulated scenario.** This project uses a public dataset. The business scenario, the
> stakeholders and the questions below were formulated independently for this analysis. No
> organisation commissioned the work, and the retailer behind the data is anonymous.

## 1. Business context

The data come from a UK-based, registered, non-store online retailer that mainly sells unique
all-occasion giftware; many of its customers are wholesalers (UCI Machine Learning Repository,
Chen, 2012). A related study by the dataset's creator, using the same retailer's 2011 data,
describes a firm of about 80 staff, established in 1981, that moved from catalogue and telephone
sales to its own website and also sells through Amazon.co.uk (Chen, Sain and Guo, 2012).

Industry background: online sales were a small but growing share of retail in Great Britain in
the data period (6.2% of retail sales in 2009, 7.3% in 2010, 8.3% in 2011; ONS series J4MC,
accessed 10 December 2026). These figures describe consumer retail across Great Britain, not this
partly wholesale retailer; they are context, not a benchmark.

## 2. Business problem

The commercial team sells to a large base of small and medium accounts, many of them repeat
wholesale buyers, but has no shared view of three things:

1. whether revenue is growing because the business gains customers, because customers buy more
   often, or because orders get larger;
2. how many new customers come back, and how much revenue depends on a small group of accounts;
3. how large cancellations are and where they come from.

Without that view, retention and account-management effort cannot be targeted, and revenue
risk from losing a few large accounts is not measured.

## 3. Aim and objectives

**Aim:** give the commercial team an evidence base for retention and account-management
decisions, built from the transaction history with SQL.

| # | Objective | Measured by |
|---|---|---|
| O1 | Explain the change in net revenue between two comparable 12-month periods | Driver decomposition: customers x orders per customer x revenue per order |
| O2 | Measure customer retention and repeat purchase by acquisition cohort | Cohort retention matrix, 90/365-day repeat rates, Y1 -> Y2 retention |
| O3 | Quantify revenue concentration and dependency on the largest accounts | Top 1/10/20% shares, Gini, stability of the top 10% |
| O4 | Segment customers for CRM action | RFM segments with size, revenue share and recommended action |
| O5 | Size cancellations and locate where they concentrate | Cancellation rate (all and merchandise), concentration by customer, product, country |
| O6 | Compare international markets with the UK | Revenue share, growth, value per customer, retention with confidence intervals |

## 4. Stakeholders and decisions

| Stakeholder | Interest | Decisions the analysis supports |
|---|---|---|
| Head of E-commerce | Revenue growth and its drivers | Where to invest: acquisition, frequency (re-ordering) or basket size |
| CRM / retention manager | Repeat purchase, lapsing customers | Which segments to protect, convert, win back or deprioritise; timing of follow-up contact |
| Finance | Revenue quality and risk | Exposure to the largest accounts; size of cancellations and credits; reliability of customer-level reporting |
| Key-account / sales team (secondary) | Large accounts | Which accounts need named ownership |

## 5. Business questions

Problem vs question vs task vs finding: the *problem* is the missing view described in section 2;
each *question* below is answerable with data; the *technical tasks* are the SQL steps in
`sql/`; the *findings* are in the report (Chapter 6).

| BQ | Question | Why it matters | Who needs it | Decision influenced | KPI(s) | Data required | Method | Answerable with this data? |
|---|---|---|---|---|---|---|---|---|
| 1 | How did net revenue develop month by month, and was the change between the two comparable 12-month periods driven by more customers, more orders per customer or more revenue per order? | Growth from frequency needs different action than growth from acquisition | Head of E-commerce, Finance | Budget split between acquisition, re-ordering and basket-size initiatives | Net revenue, active customers, orders per customer, net revenue per order, YoY % | Invoice lines with date, value, customer | Monthly aggregation, log decomposition of identified revenue, YoY by month | Yes, for identified customers; unidentified revenue (no Customer ID) can be sized but not decomposed |
| 2 | What share of newly acquired customers buy again, how quickly, and how does retention differ by acquisition cohort? | Repeat buyers are the revenue base (see BQ3); early drop-off is the largest leak | CRM manager | When and how to follow up first orders | Month-k cohort retention, 90/365-day repeat rate, median days to 2nd order, Y1 -> Y2 retention, net revenue retention | Customer ID, invoice dates | Cohort matrix with censoring rules | Partly: customers who bought before Dec 2009 cannot be told apart from new ones in early 2010 (left-censoring); late cohorts have short windows |
| 3 | How concentrated is net revenue across customers and products, and how stable is the group of largest customers? | High dependency on few accounts is a revenue risk | Finance, Head of E-commerce | Key-account ownership; risk monitoring | Top 1/10/20% share, top-10 accounts share, Gini, top-10% stability | Customer and product revenue per period | Ranking with window functions, Pareto curve | Yes for identified revenue (about 84% of the total in Y2) |
| 4 | Which customer segments should CRM prioritise, win back or deprioritise? | Contact budgets are finite; segments make action lists | CRM manager | Segment-specific campaigns and priorities | Segment size, revenue share, recency, frequency | Customer ID, last order date, orders, net revenue | RFM scoring (quintiles via CUME_DIST, frequency bands), rule-based segments | Yes; segments describe past behaviour, not predicted value |
| 5 | How large are cancellations relative to sales, and are they concentrated in particular months, line types, products, customers or countries? | Cancellations reduce revenue and signal service or product issues | Finance, operations | Where to investigate cancellation causes | Cancellation rate (all and merchandise), concentration shares | C invoices, product, customer, country | Aggregation, concentration, traceability to earlier purchases | Partly: cancellations do not reference the original invoice, and reasons are not recorded |
| 6 | How do non-UK markets compare with the UK on revenue, growth, customer value and retention? | International accounts may deserve different service or acquisition effort | Head of E-commerce | Market prioritisation | Revenue share, growth, revenue per customer, retention with 95% CI | Country, customer, revenue by period | Region/country aggregation, Wilson intervals, two-proportion z test | Yes, but most countries have few customers, so country-level rates are uncertain |

**Not answerable with this data** (stated so that nobody expects it):

| Question | Why not |
|---|---|
| Profit or margin by customer, product or market | No cost, margin or shipping-cost fields |
| Marketing attribution or campaign effect | No marketing, channel or campaign fields |
| Why customers stop buying | No reasons, surveys or service data; only behaviour is observed |
| Customer demographics, B2B vs consumer split | No demographic or customer-type fields; UCI notes many wholesalers but there is no flag |
| Website vs Amazon.co.uk channel performance | No channel field; whether marketplace orders are in the file is unknown |

## 6. Hypotheses (written before the analysis)

| # | Hypothesis | Tested in |
|---|---|---|
| H1 | Revenue growth between the two periods comes mainly from more active customers rather than from frequency or order value | BQ1 |
| H2 | Fewer than half of new customers place a second order within 90 days | BQ2 |
| H3 | The top 20% of customers account for at least 70% of identified net revenue, in line with published "70/20" benchmarks | BQ3 |
| H4 | Cancellation value is concentrated in a small share of customers | BQ5 |
| H5 | Y1 -> Y2 retention differs between UK and non-UK customers | BQ6 (two-sided test, alpha = 0.05) |

## 7. Key performance indicators

Definitions are fixed in `docs/methodology.md` section 3. Headline KPIs: net revenue; active
identified customers; orders per customer; net revenue per order; Y1 -> Y2 customer retention;
net revenue retention; month-1/3/6/12 cohort retention; 90- and 365-day repeat-purchase rate;
top 1/10/20% revenue share; Gini coefficient; RFM segment size and revenue share; cancellation
rate (all lines and merchandise only); share of revenue without a Customer ID.

## 8. Definition of success

- Every business question is answered with validated figures, or the report states why it
  cannot be answered.
- All reconciliation checks pass (`results/check_model.csv`, `results/check_analysis.csv`) and the
  headline numbers agree between SQL and an independent pandas implementation
  (`results/validation_cross_check.csv`).
- The whole analysis rebuilds from the published source file with one command.
- Each recommendation names its evidence, owner, risk and success measure.

## 9. Scope and exclusions

- **In scope:** all invoice lines from 1 Dec 2009 to 9 Dec 2011, all countries. Revenue analyses
  include buyers without a Customer ID; customer analyses use identified customers only.
- **Comparison periods:** Y1 = Dec 2009 - Nov 2010 and Y2 = Dec 2010 - Nov 2011, two complete
  12-month periods; December 2011 (9 days) is reported but never compared as a month.
- **Out of scope:** profit, attribution, churn reasons, demographics (not in the data);
  predictive churn or lifetime-value models (future work, see report Chapter 9).

## 10. Deliverables

| Deliverable | Location |
|---|---|
| Reproducible SQL pipeline (profiling, cleaning, star schema, analysis, checks) | `sql/`, `src/run_sql.py`, `run_all.py` |
| Result tables behind every reported number | `results/*.csv` |
| Charts and a one-page KPI summary (static executive dashboard) | `visuals/` |
| Documentation (this file, provenance, dictionary, quality, cleaning, methodology, validation) | `docs/` |
| Analytical report | `reports/report.md`, `reports/final_report.pdf` |
| Automated tests | `tests/` |
