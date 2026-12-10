-- =============================================================================
-- 15_bq6_international.sql
-- BQ6 International markets
--   How do non-UK markets compare with the UK on revenue, growth, customer value
--   and retention, and are the retention differences larger than chance?
-- Populations:
--   revenue           : all clean lines, by the country on the invoice (includes
--                       unidentified buyers)
--   customer metrics  : identified customers by primary_country (dim_customer)
--   retention         : customers active in Y1; retained = also active in Y2
-- Statistics: Wilson 95% interval for each retention rate; two-proportion z test
--   (pooled) and a Wald 95% interval for the UK vs non-UK difference. |z| > 1.96
--   means p < 0.05; the exact p-value is cross-checked in src/validate_with_pandas.py.
-- Small samples: countries with fewer than 30 Y1 customers are flagged; their
--   retention rates are shown with wide intervals and are not ranked.
-- Tables : v_order, fact_sales_line, dim_country, dim_customer
-- =============================================================================

-- Customer-level Y1/Y2 activity with primary country (grain: one row per customer) --
DROP TABLE IF EXISTS tmp_customer_years;
CREATE TABLE tmp_customer_years AS
SELECT o.customer_key,
       c.primary_country,
       co.region,
       MAX(o.txn_type = 'sale' AND o.analysis_year LIKE 'Y1%')                AS active_y1,
       MAX(o.txn_type = 'sale' AND o.analysis_year LIKE 'Y2%')                AS active_y2,
       SUM(CASE WHEN o.analysis_year LIKE 'Y2%' THEN o.order_value ELSE 0 END) AS net_revenue_y2,
       SUM(o.txn_type = 'sale' AND o.analysis_year LIKE 'Y2%')                AS orders_y2
FROM v_order AS o
JOIN dim_customer AS c  ON c.customer_key = o.customer_key
JOIN dim_country  AS co ON co.country_name = c.primary_country
WHERE o.customer_key > 0 AND o.is_partial_month = 0
GROUP BY o.customer_key, c.primary_country, co.region;

-- 1. Region summary (grain: one row per region) --------------------------------------
DROP TABLE IF EXISTS rpt_bq6_region_summary;
CREATE TABLE rpt_bq6_region_summary AS
WITH rev AS (
    SELECT co.region,
           SUM(CASE WHEN d.analysis_year LIKE 'Y1%' THEN f.line_value ELSE 0 END) AS rev_y1,
           SUM(CASE WHEN d.analysis_year LIKE 'Y2%' THEN f.line_value ELSE 0 END) AS rev_y2
    FROM fact_sales_line AS f
    JOIN dim_country AS co USING (country_key)
    JOIN dim_date    AS d  USING (date_key)
    GROUP BY co.region
),
cust AS (
    SELECT region,
           SUM(active_y2)                                                         AS customers_y2,
           SUM(CASE WHEN active_y2 = 1 THEN net_revenue_y2 ELSE 0 END)            AS cust_rev_y2,
           SUM(CASE WHEN active_y2 = 1 THEN orders_y2 ELSE 0 END)                 AS orders_y2,
           SUM(active_y1)                                                         AS n_y1,
           SUM(active_y1 AND active_y2)                                           AS retained
    FROM tmp_customer_years
    GROUP BY region
),
w AS (
    SELECT c.*, 1.0 * retained / n_y1 AS p, 1.96 AS z FROM cust AS c WHERE n_y1 > 0
)
SELECT r.region,
       ROUND(r.rev_y2, 2)                                                     AS net_revenue_y2,
       ROUND(100.0 * r.rev_y2 / SUM(r.rev_y2) OVER (), 2)                     AS pct_of_net_revenue_y2,
       ROUND(100.0 * (r.rev_y2 / r.rev_y1 - 1), 2)                            AS revenue_growth_y1_to_y2_pct,
       w.customers_y2,
       ROUND(w.cust_rev_y2 / w.customers_y2, 2)                               AS net_revenue_per_customer_y2,
       ROUND(1.0 * w.orders_y2 / w.customers_y2, 2)                           AS orders_per_customer_y2,
       ROUND(w.cust_rev_y2 / w.orders_y2, 2)                                  AS net_revenue_per_order_y2,
       w.n_y1                                                                 AS customers_y1,
       w.retained                                                             AS retained_in_y2,
       ROUND(100.0 * w.p, 2)                                                  AS retention_pct,
       ROUND(100.0 * ((w.p + w.z * w.z / (2 * w.n_y1))
             - w.z * sqrt(w.p * (1 - w.p) / w.n_y1 + w.z * w.z / (4.0 * w.n_y1 * w.n_y1)))
             / (1 + w.z * w.z / w.n_y1), 2)                                   AS retention_ci95_low,
       ROUND(100.0 * ((w.p + w.z * w.z / (2 * w.n_y1))
             + w.z * sqrt(w.p * (1 - w.p) / w.n_y1 + w.z * w.z / (4.0 * w.n_y1 * w.n_y1)))
             / (1 + w.z * w.z / w.n_y1), 2)                                   AS retention_ci95_high
FROM rev AS r
LEFT JOIN w USING (region)
ORDER BY r.rev_y2 DESC;

-- 2. Country summary (grain: one row per country with Y2 net revenue >= GBP 20,000) --
DROP TABLE IF EXISTS rpt_bq6_country_summary;
CREATE TABLE rpt_bq6_country_summary AS
WITH rev AS (
    SELECT co.country_name, co.country_label, co.region,
           SUM(CASE WHEN d.analysis_year LIKE 'Y1%' THEN f.line_value ELSE 0 END) AS rev_y1,
           SUM(CASE WHEN d.analysis_year LIKE 'Y2%' THEN f.line_value ELSE 0 END) AS rev_y2
    FROM fact_sales_line AS f
    JOIN dim_country AS co USING (country_key)
    JOIN dim_date    AS d  USING (date_key)
    GROUP BY co.country_name, co.country_label, co.region
),
cust AS (
    SELECT primary_country AS country_name,
           SUM(active_y2)                                                   AS customers_y2,
           SUM(CASE WHEN active_y2 = 1 THEN net_revenue_y2 ELSE 0 END)      AS cust_rev_y2,
           SUM(CASE WHEN active_y2 = 1 THEN orders_y2 ELSE 0 END)           AS orders_y2,
           SUM(active_y1)                                                   AS n_y1,
           SUM(active_y1 AND active_y2)                                     AS retained
    FROM tmp_customer_years
    GROUP BY primary_country
)
SELECT r.country_label                                                      AS country,
       r.region,
       ROUND(r.rev_y2, 2)                                                   AS net_revenue_y2,
       ROUND(100.0 * r.rev_y2 / (SELECT SUM(rev_y2) FROM rev), 2)           AS pct_of_net_revenue_y2,
       ROUND(100.0 * (r.rev_y2 / NULLIF(r.rev_y1, 0) - 1), 2)               AS revenue_growth_y1_to_y2_pct,
       c.customers_y2,
       ROUND(c.cust_rev_y2 / NULLIF(c.customers_y2, 0), 2)                  AS net_revenue_per_customer_y2,
       ROUND(1.0 * c.orders_y2 / NULLIF(c.customers_y2, 0), 2)              AS orders_per_customer_y2,
       c.n_y1                                                               AS customers_y1,
       c.retained                                                           AS retained_in_y2,
       ROUND(100.0 * c.retained / NULLIF(c.n_y1, 0), 2)                     AS retention_pct,
       CASE WHEN c.n_y1 > 0 THEN ROUND(100.0 *
            ((1.0 * c.retained / c.n_y1 + 1.96 * 1.96 / (2 * c.n_y1))
             - 1.96 * sqrt((1.0 * c.retained / c.n_y1) * (1 - 1.0 * c.retained / c.n_y1) / c.n_y1
                           + 1.96 * 1.96 / (4.0 * c.n_y1 * c.n_y1)))
            / (1 + 1.96 * 1.96 / c.n_y1), 2) END                            AS retention_ci95_low,
       CASE WHEN c.n_y1 > 0 THEN ROUND(100.0 *
            ((1.0 * c.retained / c.n_y1 + 1.96 * 1.96 / (2 * c.n_y1))
             + 1.96 * sqrt((1.0 * c.retained / c.n_y1) * (1 - 1.0 * c.retained / c.n_y1) / c.n_y1
                           + 1.96 * 1.96 / (4.0 * c.n_y1 * c.n_y1)))
            / (1 + 1.96 * 1.96 / c.n_y1), 2) END                            AS retention_ci95_high,
       (COALESCE(c.n_y1, 0) < 30)                                           AS small_sample_flag
FROM rev AS r
LEFT JOIN cust AS c USING (country_name)
WHERE r.rev_y2 >= 20000
ORDER BY r.rev_y2 DESC;

-- 3. UK vs non-UK retention test (grain: one row) ------------------------------------
-- Excludes customers whose primary country is 'Unspecified'.
DROP TABLE IF EXISTS rpt_bq6_retention_test;
CREATE TABLE rpt_bq6_retention_test AS
WITH g AS (
    SELECT SUM(CASE WHEN region = 'United Kingdom' THEN active_y1 ELSE 0 END)                AS n_uk,
           SUM(CASE WHEN region = 'United Kingdom' THEN active_y1 AND active_y2 ELSE 0 END)  AS x_uk,
           SUM(CASE WHEN region NOT IN ('United Kingdom', 'Unknown') THEN active_y1 ELSE 0 END) AS n_int,
           SUM(CASE WHEN region NOT IN ('United Kingdom', 'Unknown') THEN active_y1 AND active_y2 ELSE 0 END) AS x_int
    FROM tmp_customer_years
),
p AS (
    SELECT n_uk, x_uk, n_int, x_int,
           1.0 * x_uk / n_uk                    AS p_uk,
           1.0 * x_int / n_int                  AS p_int,
           1.0 * (x_uk + x_int) / (n_uk + n_int) AS p_pool
    FROM g
)
SELECT n_uk           AS uk_customers_y1,
       x_uk           AS uk_retained,
       ROUND(100.0 * p_uk, 2)  AS uk_retention_pct,
       n_int          AS intl_customers_y1,
       x_int          AS intl_retained,
       ROUND(100.0 * p_int, 2) AS intl_retention_pct,
       ROUND(100.0 * (p_int - p_uk), 2) AS difference_pct_points,
       ROUND(100.0 * ((p_int - p_uk) - 1.96 * sqrt(p_uk * (1 - p_uk) / n_uk + p_int * (1 - p_int) / n_int)), 2)
                                        AS difference_ci95_low,
       ROUND(100.0 * ((p_int - p_uk) + 1.96 * sqrt(p_uk * (1 - p_uk) / n_uk + p_int * (1 - p_int) / n_int)), 2)
                                        AS difference_ci95_high,
       ROUND((p_int - p_uk) / sqrt(p_pool * (1 - p_pool) * (1.0 / n_uk + 1.0 / n_int)), 3)
                                        AS z_statistic
FROM p;

DROP TABLE IF EXISTS tmp_customer_years;
