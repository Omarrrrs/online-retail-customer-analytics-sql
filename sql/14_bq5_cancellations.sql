-- =============================================================================
-- 14_bq5_cancellations.sql
-- BQ5 Cancellations and returns
--   How large are cancellations relative to sales, and are they concentrated in
--   particular months, line types, products, customers or countries?
-- Definitions:
--   cancellation value = -SUM(line_value) of clean lines on 'C' invoices (GBP > 0)
--   gross sales        = SUM(line_value) of clean lines on sale invoices
--   cancellation rate  = cancellation value / gross sales, same period and scope.
--   Cancellations are dated on the cancellation invoice; the original sale is not
--   referenced in the data, so a rate by month compares cancellations with that
--   month's sales, not with the sales they reverse.
-- Excluded upstream: the order-entry error pairs (rule R09), which would otherwise
--   inflate both gross sales and cancellations; see results/cleaning_audit.csv.
-- Tables : fact_sales_line, fact_order, dim_date, dim_product, dim_country, dim_customer
-- =============================================================================

-- 1. Summary by period (grain: one row per analysis period) -------------------------
DROP TABLE IF EXISTS rpt_bq5_summary;
CREATE TABLE rpt_bq5_summary AS
WITH o AS (
    SELECT * FROM v_order
),
cust AS (
    SELECT analysis_year,
           COUNT(DISTINCT CASE WHEN txn_type = 'sale' AND customer_key > 0 THEN customer_key END) AS buyers,
           COUNT(DISTINCT CASE WHEN txn_type = 'cancellation' AND customer_key > 0 THEN customer_key END) AS cancelling
    FROM o GROUP BY analysis_year
)
SELECT o.analysis_year,
       ROUND(SUM(CASE WHEN txn_type = 'sale' THEN order_value ELSE 0 END), 2)          AS gross_sales,
       ROUND(-SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END), 2) AS cancellation_value,
       ROUND(100.0 * -SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END)
             / SUM(CASE WHEN txn_type = 'sale' THEN order_value ELSE 0 END), 2)        AS cancellation_rate_pct,
       -- merchandise only: excludes manual credits, postage and discount lines
       ROUND(100.0 * -SUM(CASE WHEN txn_type = 'cancellation' THEN product_value ELSE 0 END)
             / SUM(CASE WHEN txn_type = 'sale' THEN product_value ELSE 0 END), 2)      AS merch_cancellation_rate_pct,
       SUM(txn_type = 'sale')                                                          AS sale_invoices,
       SUM(txn_type = 'cancellation')                                                  AS cancellation_invoices,
       ROUND(100.0 * SUM(txn_type = 'cancellation') / SUM(txn_type = 'sale'), 2)      AS cancellations_per_100_orders,
       ROUND(100.0 * -SUM(CASE WHEN txn_type = 'cancellation' AND customer_key > 0 THEN order_value ELSE 0 END)
             / -SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END), 2) AS pct_cancel_value_identified,
       c.buyers                                                                        AS identified_buyers,
       c.cancelling                                                                    AS identified_cancelling_customers,
       ROUND(100.0 * c.cancelling / c.buyers, 2)                                       AS pct_buyers_with_cancellation
FROM o JOIN cust AS c USING (analysis_year)
GROUP BY o.analysis_year;

-- 2. Monthly cancellation rate (grain: one row per month) ----------------------------
DROP TABLE IF EXISTS rpt_bq5_monthly;
CREATE TABLE rpt_bq5_monthly AS
SELECT year_month,
       MAX(is_partial_month)                                                           AS is_partial_month,
       ROUND(SUM(CASE WHEN txn_type = 'sale' THEN order_value ELSE 0 END), 2)          AS gross_sales,
       ROUND(-SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END), 2) AS cancellation_value,
       ROUND(100.0 * -SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END)
             / SUM(CASE WHEN txn_type = 'sale' THEN order_value ELSE 0 END), 2)        AS cancellation_rate_pct,
       ROUND(100.0 * -SUM(CASE WHEN txn_type = 'cancellation' THEN product_value ELSE 0 END)
             / SUM(CASE WHEN txn_type = 'sale' THEN product_value ELSE 0 END), 2)      AS merch_cancellation_rate_pct,
       SUM(txn_type = 'cancellation')                                                  AS cancellation_invoices
FROM v_order
GROUP BY year_month
ORDER BY year_month;

-- 3. Cancellation value by line type (grain: one row per line category) --------------
DROP TABLE IF EXISTS rpt_bq5_by_line_type;
CREATE TABLE rpt_bq5_by_line_type AS
SELECT line_category,
       ROUND(SUM(CASE WHEN txn_type = 'sale' THEN line_value ELSE 0 END), 2)           AS gross_sales,
       ROUND(-SUM(CASE WHEN txn_type = 'cancellation' THEN line_value ELSE 0 END), 2)  AS cancellation_value,
       ROUND(100.0 * -SUM(CASE WHEN txn_type = 'cancellation' THEN line_value ELSE 0 END)
             / SUM(-SUM(CASE WHEN txn_type = 'cancellation' THEN line_value ELSE 0 END)) OVER (), 2)
                                                                                       AS pct_of_cancellation_value,
       SUM(txn_type = 'cancellation')                                                  AS cancellation_lines
FROM fact_sales_line
GROUP BY line_category
ORDER BY cancellation_value DESC;

-- 4. Products with the largest cancelled value (grain: one row per product, top 15) --
DROP TABLE IF EXISTS rpt_bq5_top_products;
CREATE TABLE rpt_bq5_top_products AS
WITH p AS (
    SELECT product_key,
           SUM(CASE WHEN txn_type = 'sale' THEN line_value ELSE 0 END)          AS gross_sales,
           -SUM(CASE WHEN txn_type = 'cancellation' THEN line_value ELSE 0 END) AS cancellation_value,
           SUM(txn_type = 'cancellation')                                       AS cancellation_lines,
           COUNT(DISTINCT CASE WHEN txn_type = 'cancellation' THEN customer_key END) AS cancelling_buyers
    FROM fact_sales_line
    WHERE line_category = 'product'
    GROUP BY product_key
)
SELECT ROW_NUMBER() OVER (ORDER BY p.cancellation_value DESC)                     AS rank_by_cancelled_value,
       d.stock_code, d.description,
       ROUND(p.cancellation_value, 2)                                             AS cancellation_value,
       ROUND(100.0 * p.cancellation_value / SUM(p.cancellation_value) OVER (), 2) AS pct_of_product_cancellations,
       ROUND(p.gross_sales, 2)                                                    AS gross_sales,
       ROUND(100.0 * p.cancellation_value / p.gross_sales, 2)                     AS cancellation_rate_pct,
       p.cancellation_lines, p.cancelling_buyers
FROM p JOIN dim_product AS d USING (product_key)
WHERE p.gross_sales > 0
ORDER BY p.cancellation_value DESC
LIMIT 15;

-- 5. Concentration of cancellations across customers ---------------------------------
-- Grain: one row per metric. Identified customers with >= 1 cancellation line.
DROP TABLE IF EXISTS rpt_bq5_customer_concentration;
CREATE TABLE rpt_bq5_customer_concentration AS
WITH c AS (
    SELECT customer_key,
           -SUM(CASE WHEN txn_type = 'cancellation' THEN line_value ELSE 0 END) AS cancel_value,
           SUM(CASE WHEN txn_type = 'sale' THEN line_value ELSE 0 END)          AS gross_sales
    FROM fact_sales_line
    WHERE customer_key > 0
    GROUP BY customer_key
),
r AS (
    SELECT *, ROW_NUMBER() OVER (ORDER BY cancel_value DESC) AS rnk,
           COUNT(*) OVER () AS n, SUM(cancel_value) OVER () AS total
    FROM c WHERE cancel_value > 0
)
SELECT 'identified customers with at least one cancellation' AS metric,
       MAX(n) AS value, NULL AS pct
FROM r
UNION ALL
SELECT 'share of identified cancellation value from the top 1% of these customers', NULL,
       ROUND(100.0 * SUM(CASE WHEN rnk <= ceil(0.01 * n) THEN cancel_value END) / MAX(total), 2) FROM r
UNION ALL
SELECT 'share of identified cancellation value from the top 10% of these customers', NULL,
       ROUND(100.0 * SUM(CASE WHEN rnk <= ceil(0.10 * n) THEN cancel_value END) / MAX(total), 2) FROM r
UNION ALL
SELECT 'share of identified cancellation value from the top 10 customers', NULL,
       ROUND(100.0 * SUM(CASE WHEN rnk <= 10 THEN cancel_value END) / MAX(total), 2) FROM r
UNION ALL
SELECT 'cancellation rate of the top 10 cancelling customers (cancelled / their gross sales)', NULL,
       ROUND(100.0 * SUM(CASE WHEN rnk <= 10 THEN cancel_value END)
             / SUM(CASE WHEN rnk <= 10 THEN gross_sales END), 2) FROM r
UNION ALL
SELECT 'median cancellation rate of cancelling customers with gross sales > 0', NULL,
       (SELECT ROUND(100.0 * AVG(rate), 2) FROM (
            SELECT rate, ROW_NUMBER() OVER (ORDER BY rate) AS i, COUNT(*) OVER () AS m
            FROM (SELECT cancel_value / gross_sales AS rate FROM r WHERE gross_sales > 0))
        WHERE i IN ((m + 1) / 2, (m + 2) / 2));

-- 6. Cancellation rate by country (grain: one row per country, gross sales >= 50k) --
DROP TABLE IF EXISTS rpt_bq5_by_country;
CREATE TABLE rpt_bq5_by_country AS
SELECT co.country_label,
       co.region,
       ROUND(SUM(CASE WHEN f.txn_type = 'sale' THEN f.line_value ELSE 0 END), 2)          AS gross_sales,
       ROUND(-SUM(CASE WHEN f.txn_type = 'cancellation' THEN f.line_value ELSE 0 END), 2) AS cancellation_value,
       ROUND(100.0 * -SUM(CASE WHEN f.txn_type = 'cancellation' THEN f.line_value ELSE 0 END)
             / SUM(CASE WHEN f.txn_type = 'sale' THEN f.line_value ELSE 0 END), 2)        AS cancellation_rate_pct,
       COUNT(DISTINCT CASE WHEN f.customer_key > 0 THEN f.customer_key END)               AS identified_customers
FROM fact_sales_line AS f
JOIN dim_country AS co USING (country_key)
GROUP BY co.country_label, co.region
HAVING SUM(CASE WHEN f.txn_type = 'sale' THEN f.line_value ELSE 0 END) >= 50000
ORDER BY cancellation_rate_pct DESC;

-- 7. Traceability: can a cancelled product line be matched to an earlier purchase? --
-- Grain: one row. Identified merchandise cancellation lines only.
DROP TABLE IF EXISTS rpt_bq5_traceability;
CREATE TABLE rpt_bq5_traceability AS
WITH c AS (
    SELECT line_id, customer_key, product_key, invoice_ts, -line_value AS cancel_value
    FROM fact_sales_line
    WHERE txn_type = 'cancellation' AND line_category = 'product' AND customer_key > 0
),
m AS (
    SELECT c.line_id, c.cancel_value,
           EXISTS (SELECT 1 FROM fact_sales_line AS s
                   WHERE s.customer_key = c.customer_key AND s.product_key = c.product_key
                     AND s.txn_type = 'sale' AND s.invoice_ts <= c.invoice_ts) AS has_prior_sale,
           (c.invoice_ts < '2010-03-01')                                          AS in_first_quarter
    FROM c
)
SELECT COUNT(*)                                                       AS cancellation_lines,
       SUM(has_prior_sale)                                            AS lines_with_prior_purchase,
       ROUND(100.0 * SUM(has_prior_sale) / COUNT(*), 2)               AS pct_lines_with_prior_purchase,
       ROUND(100.0 * SUM(CASE WHEN has_prior_sale THEN cancel_value END) / SUM(cancel_value), 2)
                                                                      AS pct_value_with_prior_purchase,
       ROUND(100.0 * SUM(CASE WHEN in_first_quarter AND NOT has_prior_sale THEN 1 ELSE 0 END)
             / NULLIF(SUM(NOT has_prior_sale), 0), 2)                 AS pct_unmatched_in_dec09_to_feb10
FROM m;
