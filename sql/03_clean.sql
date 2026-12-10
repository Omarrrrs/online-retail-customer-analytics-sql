-- =============================================================================
-- 03_clean.sql  (Phase 4: apply the cleaning plan and record the audit trail)
-- Purpose     : Keep only customer-facing sales and cancellation lines; record how
--               many rows and how much value each rule removed.
-- Input       : stg_lines (all raw rows, typed and flagged)
-- Outputs     : clean_lines (view)     grain: one row per retained invoice line
--               rpt_cleaning_audit     grain: one row per cleaning rule, in order
--               rpt_cleaning_retained_flags grain: one row per retained-but-flagged issue
--               rpt_duplicate_sensitivity   grain: one row per metric
--               rpt_cleaning_large_lines    grain: one row per extreme line (evidence for R09)
-- Rules (first match wins, see 02_staging.sql):
--   R01 sheet-overlap duplicate ............ removed (same rows exist in the other sheet)
--   R02 bad-debt adjustment (A invoice) .... removed (accounting write-off, not a sale)
--   R03 stock adjustment ................... removed (negative qty, price 0, no customer)
--   R04 zero unit price .................... removed (no revenue; distorts unit counts)
--   R05 fees and financial charges ......... removed (costs paid by the retailer)
--   R06 internal adjustments/samples/tests . removed (not customer transactions)
--   R07 gift vouchers ...................... removed (voucher sales are not merchandise)
--   R08 cancellation with positive quantity  removed (1 row, sign inconsistent)
--   R09 order-entry error pair ............. removed (extreme line reversed within 1 day)
-- Retained but flagged (not removed): exact duplicate copies, missing Customer ID,
--   Unspecified country. Populations are chosen per analysis instead.
-- =============================================================================

-- clean_lines is a view (not a copy) to keep the database small; stg_lines is
-- indexed and the view is only scanned when the star schema is built.
DROP VIEW IF EXISTS clean_lines;
CREATE VIEW clean_lines AS
SELECT line_id,
       invoice_no,
       invoice_prefix,
       txn_type,                       -- 'sale' or 'cancellation' only, after cleaning
       stock_code,
       description,
       line_category,                  -- product | postage | manual | discount
       quantity,                       -- negative on cancellations
       unit_price,
       line_value,                     -- quantity * unit_price, GBP, signed
       invoice_ts,
       invoice_date,
       invoice_month,
       customer_id,                    -- NULL = unidentified (guest / no account)
       country,
       is_exact_duplicate_copy
FROM stg_lines
WHERE exclusion_reason IS NULL;

-- Audit trail: rows and value removed by each rule, with running row counts -------
DROP TABLE IF EXISTS rpt_cleaning_audit;
CREATE TABLE rpt_cleaning_audit AS
WITH totals AS (
    SELECT COUNT(*) AS raw_rows, SUM(line_value) AS raw_value FROM stg_lines
),
by_rule AS (
    SELECT exclusion_reason AS rule,
           COUNT(*)                        AS rows_removed,
           SUM(line_value)                 AS value_removed,
           SUM(customer_id IS NOT NULL)    AS rows_removed_with_customer_id
    FROM stg_lines
    WHERE exclusion_reason IS NOT NULL
    GROUP BY exclusion_reason
)
SELECT 'R00 raw rows loaded'                                   AS rule,
       NULL AS rows_removed, NULL AS value_removed, NULL AS rows_removed_with_customer_id,
       raw_rows AS rows_remaining, ROUND(raw_value, 2) AS value_remaining
FROM totals
UNION ALL
SELECT rule,
       rows_removed,
       ROUND(value_removed, 2),
       rows_removed_with_customer_id,
       (SELECT raw_rows FROM totals)
         - SUM(rows_removed) OVER (ORDER BY rule ROWS UNBOUNDED PRECEDING),
       ROUND((SELECT raw_value FROM totals)
         - SUM(value_removed) OVER (ORDER BY rule ROWS UNBOUNDED PRECEDING), 2)
FROM by_rule
ORDER BY rule;

-- Issues retained on purpose, with their size in the clean data -------------------
-- F05 looks for manual ('M') credit lines that are re-billed as an equal-value manual
-- charge within one day under a different or missing Customer ID (an invoice moved
-- from an account to a guest sale, or the reverse). Such pairs net to ~zero in total
-- revenue but move value between identified and unidentified buyers; value_flagged
-- for F05 is the net effect on IDENTIFIED customers only.
DROP TABLE IF EXISTS rpt_cleaning_retained_flags;
CREATE TABLE rpt_cleaning_retained_flags AS
WITH manual AS MATERIALIZED (
    SELECT line_id, txn_type, customer_id, line_value, invoice_ts
    FROM clean_lines
    WHERE line_category = 'manual'
),
rebill_pairs AS (
    SELECT c.line_id AS credit_line_id, s.line_id AS charge_line_id
    FROM manual AS c
    JOIN manual AS s
      ON  c.txn_type = 'cancellation' AND s.txn_type = 'sale'
      AND ABS(c.line_value + s.line_value) < 0.005
      AND ABS(julianday(s.invoice_ts) - julianday(c.invoice_ts)) <= 1
      AND c.customer_id IS NOT s.customer_id
),
rebill_lines AS (
    SELECT credit_line_id AS line_id FROM rebill_pairs
    UNION
    SELECT charge_line_id FROM rebill_pairs
),
net AS (SELECT SUM(line_value) AS v FROM clean_lines)
SELECT 'F01 exact duplicate copies kept as genuine basket lines' AS flag,
       SUM(is_exact_duplicate_copy)                                         AS rows_flagged,
       ROUND(SUM(CASE WHEN is_exact_duplicate_copy = 1 THEN line_value END), 2) AS value_flagged,
       ROUND(100.0 * SUM(CASE WHEN is_exact_duplicate_copy = 1 THEN line_value END)
             / SUM(line_value), 3)                                          AS pct_of_net_value
FROM clean_lines
UNION ALL
SELECT 'F02 missing Customer ID (kept for revenue, excluded from customer analyses)',
       SUM(customer_id IS NULL),
       ROUND(SUM(CASE WHEN customer_id IS NULL THEN line_value END), 2),
       ROUND(100.0 * SUM(CASE WHEN customer_id IS NULL THEN line_value END) / SUM(line_value), 3)
FROM clean_lines
UNION ALL
SELECT 'F03 country Unspecified or European Community',
       SUM(country IN ('Unspecified', 'European Community')),
       ROUND(SUM(CASE WHEN country IN ('Unspecified', 'European Community') THEN line_value END), 2),
       ROUND(100.0 * SUM(CASE WHEN country IN ('Unspecified', 'European Community') THEN line_value END)
             / SUM(line_value), 3)
FROM clean_lines
UNION ALL
SELECT 'F04 non-merchandise but customer-facing lines (postage, manual, discount)',
       SUM(line_category <> 'product'),
       ROUND(SUM(CASE WHEN line_category <> 'product' THEN line_value END), 2),
       ROUND(100.0 * SUM(CASE WHEN line_category <> 'product' THEN line_value END) / SUM(line_value), 3)
FROM clean_lines
UNION ALL
SELECT 'F05 manual credit re-billed within 1 day to another or no Customer ID (value = effect on identified customers)',
       COUNT(*),
       ROUND(SUM(CASE WHEN m.customer_id IS NOT NULL THEN m.line_value END), 2),
       ROUND(100.0 * SUM(CASE WHEN m.customer_id IS NOT NULL THEN m.line_value END) / (SELECT v FROM net), 3)
FROM manual AS m
WHERE m.line_id IN (SELECT line_id FROM rebill_lines);

-- Sensitivity: what if the exact duplicate copies were errors and removed? --------
DROP TABLE IF EXISTS rpt_duplicate_sensitivity;
CREATE TABLE rpt_duplicate_sensitivity AS
WITH kept AS (
    SELECT SUM(line_value) AS net_value,
           COUNT(DISTINCT CASE WHEN txn_type = 'sale' THEN invoice_no END) AS orders,
           COUNT(DISTINCT customer_id) AS customers
    FROM clean_lines
),
dropped AS (
    SELECT SUM(line_value) AS net_value,
           COUNT(DISTINCT CASE WHEN txn_type = 'sale' THEN invoice_no END) AS orders,
           COUNT(DISTINCT customer_id) AS customers
    FROM clean_lines WHERE is_exact_duplicate_copy = 0
)
SELECT 'net revenue (GBP)' AS metric, ROUND(k.net_value, 2) AS value_duplicates_kept,
       ROUND(d.net_value, 2) AS value_duplicates_removed,
       ROUND(100.0 * (d.net_value - k.net_value) / k.net_value, 3) AS pct_change
FROM kept k, dropped d
UNION ALL
SELECT 'sales orders', k.orders, d.orders, ROUND(100.0 * (d.orders - k.orders) / k.orders, 3)
FROM kept k, dropped d
UNION ALL
SELECT 'identified customers', k.customers, d.customers,
       ROUND(100.0 * (d.customers - k.customers) / k.customers, 3)
FROM kept k, dropped d;

-- Evidence for rule R09: every extreme line (|quantity| >= 10,000 or |value| >= GBP 10,000)
-- outside the sheet overlap, with the rule that removed it (NULL = kept as genuine).
DROP TABLE IF EXISTS rpt_cleaning_large_lines;
CREATE TABLE rpt_cleaning_large_lines AS
SELECT invoice_no, stock_code, description, quantity, unit_price,
       ROUND(line_value, 2)               AS line_value,
       invoice_ts, customer_id,
       COALESCE(exclusion_reason, 'kept') AS treatment
FROM stg_lines
WHERE is_sheet_overlap = 0
  AND (ABS(quantity) >= 10000 OR ABS(line_value) >= 10000)
ORDER BY ABS(line_value) DESC, invoice_ts;
