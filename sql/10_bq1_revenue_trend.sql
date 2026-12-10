-- =============================================================================
-- 10_bq1_revenue_trend.sql
-- BQ1 Revenue trend and drivers
--   How did net revenue develop month by month, and was the change between the
--   two comparable 12-month periods driven by more customers, more orders per
--   customer or more revenue per order?
-- Definitions (docs/methodology.md):
--   net revenue      = SUM(line_value) over clean sale and cancellation lines
--                      (merchandise + postage + manual + discount lines, GBP)
--   gross sales      = value of sale invoices;  cancellations = -value of C invoices
--   active customer  = identified customer with >= 1 sale invoice in the period
--   orders           = distinct sale invoices
--   Y1 = Dec 2009 - Nov 2010, Y2 = Dec 2010 - Nov 2011 (complete and comparable);
--   Dec 2011 has only 9 days of data and is flagged, never compared as a month.
-- Tables : fact_order, dim_date, dim_customer (via v_order), fact_sales_line
-- =============================================================================

-- 1. Monthly KPIs ------------------------------------------------------------------
-- Grain: one row per calendar month (2009-12 .. 2011-12).
DROP TABLE IF EXISTS rpt_bq1_monthly;
CREATE TABLE rpt_bq1_monthly AS
WITH m AS (
    SELECT year_month,
           MAX(is_partial_month)                                                   AS is_partial_month,
           COUNT(DISTINCT full_date)                                               AS trading_days,
           SUM(CASE WHEN txn_type = 'sale' THEN order_value ELSE 0 END)            AS gross_sales,
           -SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END)   AS cancellations,
           SUM(order_value)                                                        AS net_revenue,
           SUM(CASE WHEN customer_key > 0 THEN order_value ELSE 0 END)             AS net_revenue_identified,
           SUM(CASE WHEN customer_key = -1 THEN order_value ELSE 0 END)            AS net_revenue_unidentified,
           COUNT(DISTINCT CASE WHEN txn_type = 'sale' AND customer_key > 0 THEN customer_key END) AS active_customers,
           COUNT(DISTINCT CASE WHEN txn_type = 'sale' AND customer_key > 0 AND cohort_month = year_month
                               THEN customer_key END)                              AS new_customers,
           SUM(txn_type = 'sale' AND customer_key > 0)                             AS orders_identified,
           SUM(txn_type = 'sale' AND customer_key = -1)                            AS orders_unidentified
    FROM v_order
    GROUP BY year_month
)
SELECT year_month,
       is_partial_month,
       trading_days,
       ROUND(gross_sales, 2)                                          AS gross_sales,
       ROUND(cancellations, 2)                                        AS cancellations,
       ROUND(net_revenue, 2)                                          AS net_revenue,
       ROUND(net_revenue_identified, 2)                               AS net_revenue_identified,
       ROUND(net_revenue_unidentified, 2)                             AS net_revenue_unidentified,
       active_customers,
       new_customers,
       active_customers - new_customers                               AS returning_customers,
       orders_identified,
       orders_unidentified,
       ROUND(1.0 * orders_identified / active_customers, 3)           AS orders_per_customer,
       ROUND(net_revenue_identified / orders_identified, 2)           AS net_revenue_per_order,
       -- Year-on-year change for the same calendar month (NULL in the first 12 months
       -- and for the partial month, which is not comparable)
       CASE WHEN is_partial_month = 0 THEN
            ROUND(100.0 * (net_revenue / LAG(net_revenue, 12) OVER (ORDER BY year_month) - 1), 1)
       END                                                            AS net_revenue_yoy_pct,
       -- running total within each analysis year (Dec-Nov)
       ROUND(SUM(net_revenue) OVER (
                 PARTITION BY CASE WHEN year_month < '2010-12' THEN 1
                                   WHEN year_month < '2011-12' THEN 2 ELSE 3 END
                 ORDER BY year_month ROWS UNBOUNDED PRECEDING), 2)    AS net_revenue_ytd
FROM m
ORDER BY year_month;

-- 2. Y1 vs Y2 driver decomposition (identified customers) ----------------------------
-- Identity: identified net revenue = customers x orders per customer x revenue per order.
-- Taking logs makes the three effects additive: ln(R2/R1) = ln(C2/C1) + ln(F2/F1) + ln(V2/V1).
-- Each term x 100 is reported as "log points" (close to % for small changes).
-- Grain: one row per component.
DROP TABLE IF EXISTS rpt_bq1_driver_decomposition;
CREATE TABLE rpt_bq1_driver_decomposition AS
WITH y AS (
    SELECT analysis_year,
           SUM(order_value)                                                            AS net_revenue_total,
           SUM(CASE WHEN customer_key = -1 THEN order_value ELSE 0 END)                AS net_revenue_unidentified,
           SUM(CASE WHEN customer_key > 0 THEN order_value ELSE 0 END)                 AS net_revenue_identified,
           COUNT(DISTINCT CASE WHEN txn_type = 'sale' AND customer_key > 0 THEN customer_key END) AS customers,
           SUM(txn_type = 'sale' AND customer_key > 0)                                 AS orders
    FROM v_order
    WHERE is_partial_month = 0
    GROUP BY analysis_year
),
k AS (
    SELECT analysis_year, net_revenue_total, net_revenue_unidentified, net_revenue_identified,
           customers, orders,
           1.0 * orders / customers                   AS orders_per_customer,
           net_revenue_identified / orders            AS revenue_per_order
    FROM y
),
y1 AS (SELECT * FROM k WHERE analysis_year LIKE 'Y1%'),
y2 AS (SELECT * FROM k WHERE analysis_year LIKE 'Y2%')
SELECT 1 AS sort_order, 'Net revenue, all buyers (GBP)' AS component,
       ROUND(y1.net_revenue_total, 2) AS y1_value, ROUND(y2.net_revenue_total, 2) AS y2_value,
       ROUND(100.0 * (y2.net_revenue_total / y1.net_revenue_total - 1), 2) AS pct_change,
       ROUND(100.0 * ln(y2.net_revenue_total / y1.net_revenue_total), 2)   AS log_points
FROM y1, y2
UNION ALL
SELECT 2, 'Net revenue, unidentified buyers (GBP)',
       ROUND(y1.net_revenue_unidentified, 2), ROUND(y2.net_revenue_unidentified, 2),
       ROUND(100.0 * (y2.net_revenue_unidentified / y1.net_revenue_unidentified - 1), 2),
       ROUND(100.0 * ln(y2.net_revenue_unidentified / y1.net_revenue_unidentified), 2)
FROM y1, y2
UNION ALL
SELECT 3, 'Net revenue, identified customers (GBP)',
       ROUND(y1.net_revenue_identified, 2), ROUND(y2.net_revenue_identified, 2),
       ROUND(100.0 * (y2.net_revenue_identified / y1.net_revenue_identified - 1), 2),
       ROUND(100.0 * ln(y2.net_revenue_identified / y1.net_revenue_identified), 2)
FROM y1, y2
UNION ALL
SELECT 4, '  driver: active customers',
       y1.customers, y2.customers,
       ROUND(100.0 * (1.0 * y2.customers / y1.customers - 1), 2),
       ROUND(100.0 * ln(1.0 * y2.customers / y1.customers), 2)
FROM y1, y2
UNION ALL
SELECT 5, '  driver: orders per customer',
       ROUND(y1.orders_per_customer, 3), ROUND(y2.orders_per_customer, 3),
       ROUND(100.0 * (y2.orders_per_customer / y1.orders_per_customer - 1), 2),
       ROUND(100.0 * ln(y2.orders_per_customer / y1.orders_per_customer), 2)
FROM y1, y2
UNION ALL
SELECT 6, '  driver: net revenue per order (GBP)',
       ROUND(y1.revenue_per_order, 2), ROUND(y2.revenue_per_order, 2),
       ROUND(100.0 * (y2.revenue_per_order / y1.revenue_per_order - 1), 2),
       ROUND(100.0 * ln(y2.revenue_per_order / y1.revenue_per_order), 2)
FROM y1, y2
UNION ALL
SELECT 7, 'Orders, identified customers',
       y1.orders, y2.orders,
       ROUND(100.0 * (1.0 * y2.orders / y1.orders - 1), 2),
       ROUND(100.0 * ln(1.0 * y2.orders / y1.orders), 2)
FROM y1, y2
ORDER BY sort_order;

-- 3. Revenue bridge: from gross merchandise sales to net revenue --------------------
-- Grain: one row per (analysis year, bridge step). Explains what "net revenue" contains.
DROP TABLE IF EXISTS rpt_bq1_revenue_bridge;
CREATE TABLE rpt_bq1_revenue_bridge AS
WITH b AS (
    SELECT d.analysis_year,
           f.txn_type,
           f.line_category,
           SUM(f.line_value) AS value
    FROM fact_sales_line AS f
    JOIN dim_date AS d USING (date_key)
    GROUP BY 1, 2, 3
),
steps AS (
    SELECT analysis_year,
           SUM(CASE WHEN txn_type = 'sale' AND line_category = 'product'  THEN value ELSE 0 END) AS s1,
           SUM(CASE WHEN txn_type = 'sale' AND line_category = 'postage'  THEN value ELSE 0 END) AS s2,
           SUM(CASE WHEN txn_type = 'sale' AND line_category IN ('manual', 'discount') THEN value ELSE 0 END) AS s3,
           SUM(CASE WHEN txn_type = 'cancellation' AND line_category = 'product' THEN value ELSE 0 END) AS s4,
           SUM(CASE WHEN txn_type = 'cancellation' AND line_category <> 'product' THEN value ELSE 0 END) AS s5,
           SUM(value) AS total
    FROM b
    GROUP BY analysis_year
)
SELECT analysis_year, 1 AS step, 'Gross merchandise sales' AS bridge_item, ROUND(s1, 2) AS value_gbp FROM steps
UNION ALL SELECT analysis_year, 2, '+ Postage and carriage charged', ROUND(s2, 2) FROM steps
UNION ALL SELECT analysis_year, 3, '+ Manual charges and discounts on orders', ROUND(s3, 2) FROM steps
UNION ALL SELECT analysis_year, 4, '- Cancelled merchandise', ROUND(s4, 2) FROM steps
UNION ALL SELECT analysis_year, 5, '- Cancelled manual, postage and discount lines', ROUND(s5, 2) FROM steps
UNION ALL SELECT analysis_year, 6, '= Net revenue', ROUND(total, 2) FROM steps
ORDER BY analysis_year, step;

-- 4. Period totals used in the executive summary -------------------------------------
-- Grain: one row per analysis period.
DROP TABLE IF EXISTS rpt_bq1_period_totals;
CREATE TABLE rpt_bq1_period_totals AS
SELECT analysis_year,
       MIN(full_date)                                                          AS first_date,
       MAX(full_date)                                                          AS last_date,
       ROUND(SUM(order_value), 2)                                              AS net_revenue,
       ROUND(SUM(CASE WHEN txn_type = 'sale' THEN order_value ELSE 0 END), 2)  AS gross_sales,
       ROUND(-SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END), 2) AS cancellations,
       SUM(txn_type = 'sale')                                                  AS orders_all,
       COUNT(DISTINCT CASE WHEN txn_type = 'sale' AND customer_key > 0 THEN customer_key END) AS active_customers,
       ROUND(100.0 * SUM(CASE WHEN customer_key = -1 THEN order_value ELSE 0 END) / SUM(order_value), 2)
                                                                               AS pct_revenue_unidentified,
       -- seasonality: share of the period's net revenue earned in September-November
       ROUND(100.0 * SUM(CASE WHEN substr(year_month, 6, 2) IN ('09', '10', '11') THEN order_value ELSE 0 END)
             / SUM(order_value), 1)                                            AS pct_revenue_sep_to_nov
FROM v_order
GROUP BY analysis_year
UNION ALL
SELECT 'All data (2009-12-01 to 2011-12-09)', MIN(full_date), MAX(full_date),
       ROUND(SUM(order_value), 2),
       ROUND(SUM(CASE WHEN txn_type = 'sale' THEN order_value ELSE 0 END), 2),
       ROUND(-SUM(CASE WHEN txn_type = 'cancellation' THEN order_value ELSE 0 END), 2),
       SUM(txn_type = 'sale'),
       COUNT(DISTINCT CASE WHEN txn_type = 'sale' AND customer_key > 0 THEN customer_key END),
       ROUND(100.0 * SUM(CASE WHEN customer_key = -1 THEN order_value ELSE 0 END) / SUM(order_value), 2),
       NULL
FROM v_order
ORDER BY analysis_year;
