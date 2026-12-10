-- =============================================================================
-- 12_bq3_concentration.sql
-- BQ3 Revenue concentration and dependency risk
--   How concentrated is net revenue across customers and products, and how
--   stable is the group of largest customers from one year to the next?
-- Population : customers = identified customers with >= 1 sale invoice in the
--              period, valued at their net revenue in that period (sales minus
--              cancellations dated in the period). Unidentified revenue cannot be
--              attributed to customers and is reported separately.
--              products = merchandise stock codes (line_category = 'product') with
--              >= 1 sale line in the period, valued at net merchandise revenue.
-- Periods    : Y1 (Dec 2009 - Nov 2010) and Y2 (Dec 2010 - Nov 2011).
-- Tables     : fact_sales_line, dim_date, dim_customer, dim_product, dim_country
-- =============================================================================

-- Customer-period revenue (grain: one row per customer x period) ------------------
DROP TABLE IF EXISTS tmp_customer_period;
CREATE TABLE tmp_customer_period AS
SELECT d.analysis_year,
       f.customer_key,
       SUM(f.line_value)                                         AS net_revenue,
       COUNT(DISTINCT CASE WHEN f.txn_type = 'sale' THEN f.invoice_no END) AS orders
FROM fact_sales_line AS f
JOIN dim_date AS d USING (date_key)
WHERE f.customer_key > 0 AND d.is_partial_month = 0
GROUP BY d.analysis_year, f.customer_key
HAVING COUNT(DISTINCT CASE WHEN f.txn_type = 'sale' THEN f.invoice_no END) > 0;

-- Ranked customers (rank 1 = largest net revenue in the period) --------------------
DROP TABLE IF EXISTS tmp_customer_rank;
CREATE TABLE tmp_customer_rank AS
SELECT analysis_year, customer_key, net_revenue, orders,
       ROW_NUMBER() OVER w                                       AS rnk,
       COUNT(*)     OVER (PARTITION BY analysis_year)            AS n_customers,
       SUM(net_revenue) OVER (PARTITION BY analysis_year)        AS total_revenue,
       SUM(net_revenue) OVER (w ROWS UNBOUNDED PRECEDING)        AS cum_revenue
FROM tmp_customer_period
WINDOW w AS (PARTITION BY analysis_year ORDER BY net_revenue DESC, customer_key);

-- 1. Pareto curve points (grain: one row per period x customer percentile 1..100) --
DROP TABLE IF EXISTS rpt_bq3_customer_pareto;
CREATE TABLE rpt_bq3_customer_pareto AS
WITH RECURSIVE p(pct) AS (SELECT 1 UNION ALL SELECT pct + 1 FROM p WHERE pct < 100),
cut AS (
    SELECT DISTINCT analysis_year, n_customers FROM tmp_customer_rank
)
SELECT c.analysis_year,
       p.pct                                                      AS pct_of_customers,
       r.rnk                                                      AS customers_included,
       ROUND(100.0 * r.cum_revenue / r.total_revenue, 2)          AS cum_pct_of_net_revenue
FROM cut AS c
CROSS JOIN p
JOIN tmp_customer_rank AS r
  ON r.analysis_year = c.analysis_year
 AND r.rnk = CAST(ceil(p.pct * c.n_customers / 100.0) AS INTEGER)
ORDER BY c.analysis_year, p.pct;

-- 2. Concentration summary (grain: one row per period x entity) -------------------
DROP TABLE IF EXISTS rpt_bq3_concentration_summary;
CREATE TABLE rpt_bq3_concentration_summary AS
WITH cust AS (
    SELECT analysis_year,
           MAX(n_customers)                                                       AS n,
           MAX(total_revenue)                                                     AS total,
           SUM(CASE WHEN rnk <= ceil(0.01 * n_customers) THEN net_revenue END)    AS top1,
           SUM(CASE WHEN rnk <= ceil(0.10 * n_customers) THEN net_revenue END)    AS top10,
           SUM(CASE WHEN rnk <= ceil(0.20 * n_customers) THEN net_revenue END)    AS top20,
           SUM(CASE WHEN rnk <= 10 THEN net_revenue END)                          AS top10_accounts,
           SUM(CASE WHEN rnk >  n_customers / 2 THEN net_revenue END)             AS bottom50
    FROM tmp_customer_rank
    GROUP BY analysis_year
),
-- Gini coefficient on customers with positive net revenue (ascending order)
gini_c AS (
    SELECT analysis_year,
           (2.0 * SUM(i * x)) / (COUNT(*) * SUM(x)) - (COUNT(*) + 1.0) / COUNT(*) AS gini
    FROM (SELECT analysis_year, net_revenue AS x,
                 ROW_NUMBER() OVER (PARTITION BY analysis_year ORDER BY net_revenue) AS i
          FROM tmp_customer_period WHERE net_revenue > 0)
    GROUP BY analysis_year
),
all_rev AS (
    SELECT d.analysis_year, SUM(f.line_value) AS total_all_buyers
    FROM fact_sales_line AS f JOIN dim_date AS d USING (date_key)
    WHERE d.is_partial_month = 0
    GROUP BY d.analysis_year
),
prod AS (
    SELECT d.analysis_year, f.product_key, SUM(f.line_value) AS net_revenue
    FROM fact_sales_line AS f JOIN dim_date AS d USING (date_key)
    WHERE f.line_category = 'product' AND d.is_partial_month = 0
    GROUP BY d.analysis_year, f.product_key
    HAVING SUM(f.txn_type = 'sale') > 0
),
prod_rank AS (
    SELECT analysis_year, net_revenue,
           ROW_NUMBER() OVER (PARTITION BY analysis_year ORDER BY net_revenue DESC, product_key) AS rnk,
           COUNT(*) OVER (PARTITION BY analysis_year) AS n_products
    FROM prod
),
prod_sum AS (
    SELECT analysis_year, MAX(n_products) AS n, SUM(net_revenue) AS total,
           SUM(CASE WHEN rnk <= ceil(0.01 * n_products) THEN net_revenue END) AS top1,
           SUM(CASE WHEN rnk <= ceil(0.10 * n_products) THEN net_revenue END) AS top10,
           SUM(CASE WHEN rnk <= ceil(0.20 * n_products) THEN net_revenue END) AS top20,
           SUM(CASE WHEN rnk <= 10 THEN net_revenue END)                      AS top10_items,
           SUM(CASE WHEN rnk >  n_products / 2 THEN net_revenue END)          AS bottom50
    FROM prod_rank GROUP BY analysis_year
),
gini_p AS (
    SELECT analysis_year,
           (2.0 * SUM(i * x)) / (COUNT(*) * SUM(x)) - (COUNT(*) + 1.0) / COUNT(*) AS gini
    FROM (SELECT analysis_year, net_revenue AS x,
                 ROW_NUMBER() OVER (PARTITION BY analysis_year ORDER BY net_revenue) AS i
          FROM prod WHERE net_revenue > 0)
    GROUP BY analysis_year
)
SELECT c.analysis_year,
       'customers'                                          AS entity,
       c.n                                                  AS n_entities,
       ROUND(c.total, 2)                                    AS net_revenue,
       ROUND(100.0 * c.total / a.total_all_buyers, 2)       AS pct_of_all_net_revenue,
       ROUND(100.0 * c.top1 / c.total, 2)                   AS top_1pct_share,
       ROUND(100.0 * c.top10 / c.total, 2)                  AS top_10pct_share,
       ROUND(100.0 * c.top20 / c.total, 2)                  AS top_20pct_share,
       ROUND(100.0 * c.top10_accounts / c.total, 2)         AS top_10_entities_share,
       ROUND(100.0 * c.bottom50 / c.total, 2)               AS bottom_50pct_share,
       ROUND(g.gini, 3)                                     AS gini_positive_only
FROM cust AS c
JOIN gini_c AS g USING (analysis_year)
JOIN all_rev AS a USING (analysis_year)
UNION ALL
SELECT p.analysis_year, 'products', p.n, ROUND(p.total, 2),
       ROUND(100.0 * p.total / a.total_all_buyers, 2),
       ROUND(100.0 * p.top1 / p.total, 2),
       ROUND(100.0 * p.top10 / p.total, 2),
       ROUND(100.0 * p.top20 / p.total, 2),
       ROUND(100.0 * p.top10_items / p.total, 2),
       ROUND(100.0 * p.bottom50 / p.total, 2),
       ROUND(g.gini, 3)
FROM prod_sum AS p
JOIN gini_p AS g USING (analysis_year)
JOIN all_rev AS a USING (analysis_year)
ORDER BY 2, 1;

-- 3. Stability of the largest customers (Y1 top 10% -> Y2) -------------------------
-- Grain: one row per metric.
DROP TABLE IF EXISTS rpt_bq3_top_customer_stability;
CREATE TABLE rpt_bq3_top_customer_stability AS
WITH y1_top AS (
    SELECT customer_key, net_revenue AS rev_y1
    FROM tmp_customer_rank
    WHERE analysis_year LIKE 'Y1%' AND rnk <= ceil(0.10 * n_customers)
),
y2 AS (
    SELECT customer_key, net_revenue AS rev_y2, rnk, n_customers
    FROM tmp_customer_rank
    WHERE analysis_year LIKE 'Y2%'
),
y2_top AS (
    SELECT customer_key, rev_y2 FROM y2 WHERE rnk <= ceil(0.10 * n_customers)
),
j AS (
    SELECT t.customer_key, t.rev_y1, y2.rev_y2, y2.rnk, y2.n_customers
    FROM y1_top AS t LEFT JOIN y2 USING (customer_key)
)
SELECT 'Y1 top-10% customers' AS metric, COUNT(*) AS customers, NULL AS pct, ROUND(SUM(rev_y1), 2) AS net_revenue
FROM j
UNION ALL
SELECT '... of which bought again in Y2', SUM(rev_y2 IS NOT NULL),
       ROUND(100.0 * SUM(rev_y2 IS NOT NULL) / COUNT(*), 2), ROUND(SUM(rev_y2), 2)
FROM j
UNION ALL
SELECT '... of which still in the Y2 top 10%', SUM(rnk <= ceil(0.10 * n_customers)),
       ROUND(100.0 * SUM(rnk <= ceil(0.10 * n_customers)) / COUNT(*), 2),
       ROUND(SUM(CASE WHEN rnk <= ceil(0.10 * n_customers) THEN rev_y2 END), 2)
FROM j
UNION ALL
SELECT 'Y2 revenue of Y1 top-10% customers as % of their Y1 revenue', NULL,
       ROUND(100.0 * SUM(COALESCE(rev_y2, 0)) / SUM(rev_y1), 2), NULL
FROM j
UNION ALL
SELECT 'Y2 top-10% customers', COUNT(*), NULL, ROUND(SUM(rev_y2), 2) FROM y2_top
UNION ALL
SELECT '... of which new in Y2 (first order Dec 2010 or later)',
       SUM(c.cohort_month >= '2010-12'),
       ROUND(100.0 * SUM(c.cohort_month >= '2010-12') / COUNT(*), 2),
       ROUND(SUM(CASE WHEN c.cohort_month >= '2010-12' THEN t.rev_y2 END), 2)
FROM y2_top AS t JOIN dim_customer AS c USING (customer_key);

-- 4. Largest accounts in Y2 (grain: one row per customer, top 20) ------------------
DROP TABLE IF EXISTS rpt_bq3_top_customers_y2;
CREATE TABLE rpt_bq3_top_customers_y2 AS
SELECT r.rnk                                               AS rank_y2,
       r.customer_key                                      AS customer_id,
       c.primary_country,
       r.orders                                            AS orders_y2,
       ROUND(r.net_revenue, 2)                             AS net_revenue_y2,
       ROUND(100.0 * r.net_revenue / r.total_revenue, 2)   AS pct_of_identified_revenue,
       ROUND(100.0 * r.cum_revenue / r.total_revenue, 2)   AS cum_pct,
       ROUND(y1.net_revenue, 2)                            AS net_revenue_y1
FROM tmp_customer_rank AS r
JOIN dim_customer AS c USING (customer_key)
LEFT JOIN tmp_customer_rank AS y1
       ON y1.customer_key = r.customer_key AND y1.analysis_year LIKE 'Y1%'
WHERE r.analysis_year LIKE 'Y2%' AND r.rnk <= 20
ORDER BY r.rnk;

-- 5. Largest products in Y2 (grain: one row per product, top 15) -------------------
DROP TABLE IF EXISTS rpt_bq3_top_products_y2;
CREATE TABLE rpt_bq3_top_products_y2 AS
WITH p AS (
    SELECT f.product_key, SUM(f.line_value) AS net_revenue,
           SUM(CASE WHEN f.txn_type = 'sale' THEN f.quantity ELSE 0 END) AS units_sold,
           COUNT(DISTINCT CASE WHEN f.txn_type = 'sale' AND f.customer_key > 0 THEN f.customer_key END) AS buyers
    FROM fact_sales_line AS f JOIN dim_date AS d USING (date_key)
    WHERE f.line_category = 'product' AND d.analysis_year LIKE 'Y2%'
    GROUP BY f.product_key
)
SELECT ROW_NUMBER() OVER (ORDER BY p.net_revenue DESC)              AS rank_y2,
       dp.stock_code, dp.description,
       ROUND(p.net_revenue, 2)                                        AS net_revenue_y2,
       ROUND(100.0 * p.net_revenue / SUM(p.net_revenue) OVER (), 2)   AS pct_of_merchandise_revenue,
       p.units_sold, p.buyers
FROM p JOIN dim_product AS dp USING (product_key)
ORDER BY p.net_revenue DESC
LIMIT 15;

DROP TABLE IF EXISTS tmp_customer_period;
