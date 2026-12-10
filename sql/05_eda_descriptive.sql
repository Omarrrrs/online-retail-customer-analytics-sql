-- =============================================================================
-- 05_eda_descriptive.sql  (Phase 6: exploratory data analysis)
-- Question : What does a typical order, line and customer look like, when do
--            orders arrive, and how skewed are the distributions that the
--            business questions rely on?
-- Inputs   : fact_order, fact_sales_line, dim_date, dim_customer, dim_product
-- Outputs  : rpt_model_tables          grain: one row per model table
--            rpt_eda_distributions     grain: one row per measure x population
--            rpt_eda_weekday           grain: one row per day of week
--            rpt_eda_hour              grain: one row per hour of day
--            rpt_eda_customer_orders   grain: one row per order-count band
-- Filters  : sale invoices only (cancellations excluded) unless stated; the
--            partial month Dec 2011 is included (distributions, not trends).
-- Percentiles: nearest-rank method on ROW_NUMBER() over the sorted values.
-- =============================================================================

-- Size and grain of every model table (documentation of Phase 5) ------------------
DROP TABLE IF EXISTS rpt_model_tables;
CREATE TABLE rpt_model_tables AS
SELECT 'fact_sales_line' AS table_name, 'one clean invoice line' AS grain, COUNT(*) AS n_rows FROM fact_sales_line
UNION ALL SELECT 'fact_order', 'one invoice (sale order or cancellation note)', COUNT(*) FROM fact_order
UNION ALL SELECT 'fact_order (sale orders)', 'one sale invoice', COUNT(*) FROM fact_order WHERE txn_type = 'sale'
UNION ALL SELECT 'fact_order (cancellation notes)', 'one C invoice', COUNT(*) FROM fact_order WHERE txn_type = 'cancellation'
UNION ALL SELECT 'dim_customer', 'one identified customer, plus one unknown member (-1)', COUNT(*) FROM dim_customer
UNION ALL SELECT 'dim_product', 'one normalised stock code', COUNT(*) FROM dim_product
UNION ALL SELECT 'dim_country', 'one country name as recorded', COUNT(*) FROM dim_country
UNION ALL SELECT 'dim_date', 'one calendar day, 2009-12-01 to 2011-12-31', COUNT(*) FROM dim_date;

-- Distributions (order value, lines per order, line quantity, unit price, customer value)
DROP TABLE IF EXISTS rpt_eda_distributions;
CREATE TABLE rpt_eda_distributions AS
WITH vals(measure, population, v) AS (
    SELECT 'order value (GBP)', 'identified customers', order_value
    FROM fact_order WHERE txn_type = 'sale' AND customer_key > 0
    UNION ALL
    SELECT 'order value (GBP)', 'unidentified buyers', order_value
    FROM fact_order WHERE txn_type = 'sale' AND customer_key = -1
    UNION ALL
    SELECT 'lines per order', 'all sale orders', n_lines
    FROM fact_order WHERE txn_type = 'sale'
    UNION ALL
    SELECT 'units per merchandise line', 'all sale lines', quantity
    FROM fact_sales_line WHERE txn_type = 'sale' AND line_category = 'product'
    UNION ALL
    SELECT 'unit price (GBP)', 'merchandise sale lines', unit_price
    FROM fact_sales_line WHERE txn_type = 'sale' AND line_category = 'product'
    UNION ALL
    SELECT 'net revenue per customer, full period (GBP)', 'identified customers with >= 1 order', s.v
    FROM (SELECT customer_key, SUM(order_value) AS v FROM fact_order
          WHERE customer_key > 0 GROUP BY customer_key
          HAVING SUM(txn_type = 'sale') > 0) AS s
),
ranked AS (
    SELECT measure, population, v,
           ROW_NUMBER() OVER (PARTITION BY measure, population ORDER BY v) AS rn,
           COUNT(*)     OVER (PARTITION BY measure, population)           AS n
    FROM vals
)
SELECT measure,
       population,
       MAX(n)                                                                  AS n,
       ROUND(AVG(v), 2)                                                        AS mean,
       ROUND(MIN(v), 2)                                                        AS min,
       ROUND(MAX(CASE WHEN rn = CAST(ceil(0.10 * n) AS INTEGER) THEN v END), 2) AS p10,
       ROUND(MAX(CASE WHEN rn = CAST(ceil(0.25 * n) AS INTEGER) THEN v END), 2) AS p25,
       ROUND(MAX(CASE WHEN rn = CAST(ceil(0.50 * n) AS INTEGER) THEN v END), 2) AS median,
       ROUND(MAX(CASE WHEN rn = CAST(ceil(0.75 * n) AS INTEGER) THEN v END), 2) AS p75,
       ROUND(MAX(CASE WHEN rn = CAST(ceil(0.90 * n) AS INTEGER) THEN v END), 2) AS p90,
       ROUND(MAX(CASE WHEN rn = CAST(ceil(0.99 * n) AS INTEGER) THEN v END), 2) AS p99,
       ROUND(MAX(v), 2)                                                        AS max
FROM ranked
GROUP BY measure, population
ORDER BY measure, population;

-- Orders by day of week (complete periods only) ------------------------------------
DROP TABLE IF EXISTS rpt_eda_weekday;
CREATE TABLE rpt_eda_weekday AS
WITH days AS (   -- calendar days per weekday in the window, to express orders per trading day
    SELECT day_of_week, day_name, COUNT(*) AS calendar_days
    FROM dim_date WHERE full_date BETWEEN '2009-12-01' AND '2011-11-30'
    GROUP BY day_of_week, day_name
),
o AS (
    SELECT d.day_of_week,
           COUNT(*)                         AS sale_orders,
           SUM(f.order_value)               AS net_value,
           COUNT(DISTINCT d.full_date)      AS days_with_orders
    FROM fact_order AS f JOIN dim_date AS d USING (date_key)
    WHERE f.txn_type = 'sale' AND d.is_partial_month = 0
    GROUP BY d.day_of_week
)
SELECT days.day_of_week, days.day_name, days.calendar_days,
       COALESCE(o.days_with_orders, 0)                                    AS days_with_orders,
       COALESCE(o.sale_orders, 0)                                         AS sale_orders,
       ROUND(100.0 * COALESCE(o.sale_orders, 0) / SUM(COALESCE(o.sale_orders, 0)) OVER (), 2) AS pct_of_orders,
       ROUND(COALESCE(o.net_value, 0), 2)                                 AS sale_order_value
FROM days LEFT JOIN o USING (day_of_week)
ORDER BY CASE days.day_of_week WHEN 0 THEN 7 ELSE days.day_of_week END;

-- Orders by hour of day (timestamp as recorded; time zone undocumented) --------------
DROP TABLE IF EXISTS rpt_eda_hour;
CREATE TABLE rpt_eda_hour AS
SELECT CAST(strftime('%H', invoice_ts) AS INTEGER)                  AS hour_of_day,
       COUNT(*)                                                     AS sale_orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)           AS pct_of_orders
FROM fact_order
WHERE txn_type = 'sale'
GROUP BY 1
ORDER BY 1;

-- Orders per identified customer over the full period --------------------------------
DROP TABLE IF EXISTS rpt_eda_customer_orders;
CREATE TABLE rpt_eda_customer_orders AS
WITH c AS (
    SELECT customer_key,
           SUM(txn_type = 'sale')      AS orders,
           SUM(order_value)            AS net_value
    FROM fact_order
    WHERE customer_key > 0
    GROUP BY customer_key
    HAVING SUM(txn_type = 'sale') > 0
),
b AS (
    SELECT CASE WHEN orders = 1 THEN '1 order' WHEN orders = 2 THEN '2 orders'
                WHEN orders <= 4 THEN '3-4 orders' WHEN orders <= 9 THEN '5-9 orders'
                ELSE '10+ orders' END AS order_band,
           CASE WHEN orders = 1 THEN 1 WHEN orders = 2 THEN 2 WHEN orders <= 4 THEN 3
                WHEN orders <= 9 THEN 4 ELSE 5 END AS band_order,
           orders, net_value
    FROM c
)
SELECT order_band,
       COUNT(*)                                                         AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)               AS pct_customers,
       ROUND(SUM(net_value), 2)                                         AS net_revenue,
       ROUND(100.0 * SUM(net_value) / SUM(SUM(net_value)) OVER (), 2)   AS pct_net_revenue
FROM b
GROUP BY order_band, band_order
ORDER BY band_order;
