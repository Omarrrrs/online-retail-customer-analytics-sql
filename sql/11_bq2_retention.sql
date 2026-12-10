-- =============================================================================
-- 11_bq2_retention.sql
-- BQ2 Customer retention
--   What share of newly acquired customers buy again, how quickly, and how does
--   retention differ by acquisition cohort? How much of Y2 revenue came from
--   customers retained from Y1?
-- Population : identified customers only (Customer ID present); activity = placing
--              a sale invoice (cancellations are not activity).
-- Definitions:
--   cohort_month     = month of the customer's first sale invoice in the data
--   month-k retention = share of the cohort with >= 1 sale invoice in calendar month
--                      cohort_month + k
--   repeat purchase  = a sale invoice on a LATER calendar day than the first one
--                      (same-day follow-up invoices are not counted as repeat)
-- Censoring rules:
--   * Left : the business existed long before Dec 2009, so the 2009-12 "cohort"
--            mixes long-standing customers; it is flagged and excluded from the
--            acquisition-cohort summaries.
--   * Right: data ends 2011-12-09. Retention cells landing in 2011-12 are not
--            computed; repeat windows (90 / 365 days) are evaluated only for
--            customers whose window ends on or before 2011-12-09.
-- Tables : v_order, dim_customer
-- =============================================================================

-- Customer-month activity (grain: one row per customer x active month) -------------
DROP TABLE IF EXISTS tmp_customer_month;
CREATE TABLE tmp_customer_month AS
SELECT DISTINCT customer_key, year_month,
       CAST(substr(year_month, 1, 4) AS INTEGER) * 12 + CAST(substr(year_month, 6, 2) AS INTEGER) AS month_index
FROM v_order
WHERE txn_type = 'sale' AND customer_key > 0;

-- 1. Cohort retention matrix (long format) --------------------------------------------
-- Grain: one row per cohort_month x months_since_first, for every OBSERVABLE cell
-- (cohort month + k <= 2011-11). Cells with no active customer are kept as 0, so
-- size-weighted averages use the correct denominator.
DROP TABLE IF EXISTS rpt_bq2_cohort_retention;
CREATE TABLE rpt_bq2_cohort_retention AS
WITH RECURSIVE k(n) AS (
    SELECT 0 UNION ALL SELECT n + 1 FROM k WHERE n < 23
),
cohort AS (
    SELECT customer_key, cohort_month,
           CAST(substr(cohort_month, 1, 4) AS INTEGER) * 12 + CAST(substr(cohort_month, 6, 2) AS INTEGER) AS cohort_index
    FROM dim_customer
    WHERE is_identified = 1 AND cohort_month IS NOT NULL AND cohort_month <= '2011-11'
),
sizes AS (
    SELECT cohort_month, MIN(cohort_index) AS cohort_index, COUNT(*) AS cohort_size
    FROM cohort GROUP BY cohort_month
),
grid AS (   -- 2011-11 has month_index 2011 * 12 + 11
    SELECT s.cohort_month, s.cohort_index, s.cohort_size, k.n AS months_since_first
    FROM sizes AS s CROSS JOIN k
    WHERE s.cohort_index + k.n <= 2011 * 12 + 11
),
activity AS (
    SELECT c.cohort_month,
           a.month_index - c.cohort_index AS months_since_first,
           COUNT(DISTINCT a.customer_key) AS active_customers
    FROM cohort AS c
    JOIN tmp_customer_month AS a ON a.customer_key = c.customer_key
    WHERE a.year_month <= '2011-11'          -- exclude the 9-day partial month
    GROUP BY 1, 2
)
SELECT g.cohort_month,
       (g.cohort_month = '2009-12')                                   AS is_left_censored,
       g.months_since_first,
       g.cohort_size,
       COALESCE(a.active_customers, 0)                                AS active_customers,
       ROUND(100.0 * COALESCE(a.active_customers, 0) / g.cohort_size, 2) AS retention_pct
FROM grid AS g
LEFT JOIN activity AS a USING (cohort_month, months_since_first)
ORDER BY g.cohort_month, g.months_since_first;

-- 2. Per-customer repeat behaviour (grain: one row per identified customer) -----------
DROP TABLE IF EXISTS tmp_customer_repeat;
CREATE TABLE tmp_customer_repeat AS
WITH order_days AS (
    SELECT DISTINCT customer_key, full_date
    FROM v_order
    WHERE txn_type = 'sale' AND customer_key > 0
),
ranked AS (
    SELECT customer_key, full_date,
           ROW_NUMBER() OVER (PARTITION BY customer_key ORDER BY full_date) AS day_rank
    FROM order_days
)
SELECT c.customer_key,
       c.cohort_month,
       r1.full_date                                             AS first_order_date,
       r2.full_date                                             AS second_order_date,
       CAST(julianday(r2.full_date) - julianday(r1.full_date) AS INTEGER) AS days_to_second_order,
       (julianday('2011-12-09') - julianday(r1.full_date) >= 90)  AS eligible_90d,
       (julianday('2011-12-09') - julianday(r1.full_date) >= 365) AS eligible_365d
FROM dim_customer AS c
JOIN ranked AS r1 ON r1.customer_key = c.customer_key AND r1.day_rank = 1
LEFT JOIN ranked AS r2 ON r2.customer_key = c.customer_key AND r2.day_rank = 2
WHERE c.is_identified = 1;

-- 3. Repeat rates and time to second order by acquisition cohort ----------------------
-- Grain: one row per cohort month (2010-01 .. 2011-11; 2009-12 excluded: left-censored).
DROP TABLE IF EXISTS rpt_bq2_repeat_by_cohort;
CREATE TABLE rpt_bq2_repeat_by_cohort AS
WITH med AS (
    SELECT cohort_month, days_to_second_order,
           ROW_NUMBER() OVER (PARTITION BY cohort_month ORDER BY days_to_second_order) AS rn,
           COUNT(*)     OVER (PARTITION BY cohort_month)                               AS n
    FROM tmp_customer_repeat
    WHERE days_to_second_order IS NOT NULL
),
median_days AS (
    SELECT cohort_month, AVG(days_to_second_order) AS median_days_to_second_order
    FROM med
    WHERE rn IN ((n + 1) / 2, (n + 2) / 2)
    GROUP BY cohort_month
)
SELECT r.cohort_month,
       COUNT(*)                                                                    AS new_customers,
       SUM(r.eligible_90d)                                                         AS eligible_90d,
       CASE WHEN SUM(r.eligible_90d) > 0 THEN ROUND(100.0 *
            SUM(r.eligible_90d AND r.days_to_second_order <= 90) / SUM(r.eligible_90d), 2) END AS repeat_90d_pct,
       SUM(r.eligible_365d)                                                        AS eligible_365d,
       CASE WHEN SUM(r.eligible_365d) > 0 THEN ROUND(100.0 *
            SUM(r.eligible_365d AND r.days_to_second_order <= 365) / SUM(r.eligible_365d), 2) END AS repeat_365d_pct,
       ROUND(100.0 * SUM(r.days_to_second_order IS NOT NULL) / COUNT(*), 2)        AS repeat_ever_observed_pct,
       m.median_days_to_second_order
FROM tmp_customer_repeat AS r
LEFT JOIN median_days AS m USING (cohort_month)
WHERE r.cohort_month BETWEEN '2010-01' AND '2011-11'
GROUP BY r.cohort_month
ORDER BY r.cohort_month;

-- 4. Headline retention metrics -------------------------------------------------------
-- Grain: one row per metric x population.
DROP TABLE IF EXISTS rpt_bq2_retention_summary;
CREATE TABLE rpt_bq2_retention_summary AS
WITH y AS (
    SELECT customer_key,
           MAX(analysis_year LIKE 'Y1%') AS active_y1,
           MAX(analysis_year LIKE 'Y2%') AS active_y2,
           SUM(CASE WHEN analysis_year LIKE 'Y1%' THEN order_value ELSE 0 END) AS rev_y1,
           SUM(CASE WHEN analysis_year LIKE 'Y2%' THEN order_value ELSE 0 END) AS rev_y2
    FROM v_order
    WHERE customer_key > 0 AND is_partial_month = 0
    GROUP BY customer_key
),
-- activity flags only count sale invoices
act AS (
    SELECT customer_key,
           MAX(analysis_year LIKE 'Y1%') AS sold_y1,
           MAX(analysis_year LIKE 'Y2%') AS sold_y2
    FROM v_order
    WHERE customer_key > 0 AND txn_type = 'sale' AND is_partial_month = 0
    GROUP BY customer_key
),
cells AS (
    SELECT CASE WHEN cohort_month BETWEEN '2010-01' AND '2010-11' THEN 'Y1 cohorts (Jan-Nov 2010)'
                WHEN cohort_month BETWEEN '2010-12' AND '2011-11' THEN 'Y2 cohorts (Dec 2010-Nov 2011)' END AS grp,
           months_since_first, SUM(active_customers) AS active, SUM(cohort_size) AS base
    FROM rpt_bq2_cohort_retention
    WHERE cohort_month BETWEEN '2010-01' AND '2011-11'   -- 2009-12 excluded: left-censored
    GROUP BY 1, 2
),
-- month-k averages use only cohorts for which month k is observed (weighted by cohort size)
rep AS (
    SELECT CASE WHEN cohort_month BETWEEN '2010-01' AND '2010-11' THEN 'Y1 cohorts (Jan-Nov 2010)'
                WHEN cohort_month BETWEEN '2010-12' AND '2011-11' THEN 'Y2 cohorts (Dec 2010-Nov 2011)' END AS grp,
           SUM(eligible_90d) AS e90,
           SUM(eligible_90d AND days_to_second_order <= 90) AS r90,
           SUM(eligible_365d) AS e365,
           SUM(eligible_365d AND days_to_second_order <= 365) AS r365
    FROM tmp_customer_repeat
    WHERE cohort_month BETWEEN '2010-01' AND '2011-11'
    GROUP BY 1
)
SELECT 'Y1 -> Y2 customer retention' AS metric,
       'customers active in Y1 (Dec 2009 - Nov 2010)' AS population,
       SUM(sold_y1) AS base_customers,
       SUM(sold_y1 AND sold_y2) AS customers_meeting,
       ROUND(100.0 * SUM(sold_y1 AND sold_y2) / SUM(sold_y1), 2) AS value_pct
FROM act
UNION ALL
SELECT 'Net revenue retention Y1 -> Y2 (Y2 revenue of Y1 customers / their Y1 revenue)',
       'customers active in Y1',
       (SELECT SUM(sold_y1) FROM act), NULL,
       ROUND(100.0 * SUM(CASE WHEN a.sold_y1 = 1 THEN y.rev_y2 ELSE 0 END)
                   / SUM(CASE WHEN a.sold_y1 = 1 THEN y.rev_y1 ELSE 0 END), 2)
FROM y JOIN act AS a USING (customer_key)
UNION ALL
SELECT 'Share of Y2 identified net revenue from customers already active in Y1',
       'customers active in Y2 (Dec 2010 - Nov 2011)',
       SUM(a.sold_y2), SUM(a.sold_y2 AND a.sold_y1),
       ROUND(100.0 * SUM(CASE WHEN a.sold_y1 = 1 AND a.sold_y2 = 1 THEN y.rev_y2 ELSE 0 END)
                   / SUM(CASE WHEN a.sold_y2 = 1 THEN y.rev_y2 ELSE 0 END), 2)
FROM y JOIN act AS a USING (customer_key)
UNION ALL
SELECT 'Repeat purchase within 90 days', grp, e90, r90, ROUND(100.0 * r90 / e90, 2) FROM rep
UNION ALL
SELECT 'Repeat purchase within 365 days', grp, e365, r365, ROUND(100.0 * r365 / e365, 2)
FROM rep WHERE grp LIKE 'Y1%'          -- Y2 cohorts have not had 365 days to repeat
UNION ALL
SELECT 'Month-' || months_since_first || ' retention (size-weighted)', grp, base, active,
       ROUND(100.0 * active / base, 2)
FROM cells
WHERE months_since_first IN (1, 3, 6, 12)
ORDER BY metric, population;

-- 5. Y2 revenue split: retained vs new customers ------------------------------------
-- Grain: one row per customer origin.
DROP TABLE IF EXISTS rpt_bq2_y2_revenue_by_origin;
CREATE TABLE rpt_bq2_y2_revenue_by_origin AS
WITH y2 AS (
    SELECT o.customer_key,
           CASE WHEN c.cohort_month < '2010-12' THEN 'Retained: first order in Y1'
                ELSE 'New: first order in Y2' END AS origin,
           SUM(o.order_value)                     AS net_revenue,
           SUM(o.txn_type = 'sale')               AS orders
    FROM v_order AS o
    JOIN dim_customer AS c USING (customer_key)
    WHERE o.customer_key > 0 AND o.analysis_year LIKE 'Y2%'
    GROUP BY o.customer_key, origin
    HAVING SUM(o.txn_type = 'sale') > 0
)
SELECT origin,
       COUNT(*)                                                      AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)            AS pct_customers,
       ROUND(SUM(net_revenue), 2)                                    AS net_revenue,
       ROUND(100.0 * SUM(net_revenue) / SUM(SUM(net_revenue)) OVER (), 2) AS pct_net_revenue,
       ROUND(SUM(net_revenue) / COUNT(*), 2)                         AS net_revenue_per_customer,
       ROUND(1.0 * SUM(orders) / COUNT(*), 2)                        AS orders_per_customer
FROM y2
GROUP BY origin
ORDER BY origin DESC;

DROP TABLE IF EXISTS tmp_customer_month;
