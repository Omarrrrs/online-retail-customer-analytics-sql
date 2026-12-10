-- =============================================================================
-- 13_bq4_rfm_segmentation.sql
-- BQ4 Customer segmentation (RFM)
--   Which customer segments should CRM prioritise, win back or deprioritise?
-- Population : identified customers with >= 1 sale invoice (full history,
--              2009-12-01 .. 2011-12-09). Snapshot date = 2011-12-10, the day
--              after the last invoice.
-- Measures   : R = days from last sale invoice to the snapshot date
--              F = number of sale invoices (orders)
--              M = net revenue (sales minus cancellations), GBP
-- Scoring    : R and M use quintiles computed with CUME_DIST(), so tied values
--              always receive the same score (NTILE would split ties arbitrarily).
--              F uses fixed business thresholds (1 | 2 | 3-4 | 5-9 | 10+ orders),
--              because over a quarter of customers have exactly one order and
--              quintiles of a variable with so many ties are not meaningful.
-- Segments   : rule-based on the R x F grid (see CASE below); M is reported per
--              segment and used to rank customers inside a segment.
-- Tables     : v_order, dim_customer
-- =============================================================================

DROP TABLE IF EXISTS rpt_bq4_rfm_customers;
CREATE TABLE rpt_bq4_rfm_customers AS
WITH base AS (
    SELECT o.customer_key,
           MAX(CASE WHEN o.txn_type = 'sale' THEN o.full_date END)         AS last_order_date,
           SUM(o.txn_type = 'sale')                                       AS frequency,
           SUM(o.order_value)                                             AS monetary
    FROM v_order AS o
    WHERE o.customer_key > 0
    GROUP BY o.customer_key
    HAVING SUM(o.txn_type = 'sale') > 0
),
measures AS (
    SELECT customer_key, last_order_date, frequency, monetary,
           CAST(julianday('2011-12-10') - julianday(last_order_date) AS INTEGER) AS recency_days
    FROM base
),
ranked AS (
    SELECT *,
           CUME_DIST() OVER (ORDER BY recency_days) AS cd_recency,   -- small = recent
           CUME_DIST() OVER (ORDER BY monetary)     AS cd_monetary
    FROM measures
),
scored AS (
    SELECT *,
           CASE WHEN cd_recency <= 0.2 THEN 5 WHEN cd_recency <= 0.4 THEN 4
                WHEN cd_recency <= 0.6 THEN 3 WHEN cd_recency <= 0.8 THEN 2 ELSE 1 END AS r_score,
           CASE WHEN frequency >= 10 THEN 5 WHEN frequency >= 5 THEN 4
                WHEN frequency >= 3  THEN 3 WHEN frequency = 2  THEN 2 ELSE 1 END       AS f_score,
           CASE WHEN cd_monetary <= 0.2 THEN 1 WHEN cd_monetary <= 0.4 THEN 2
                WHEN cd_monetary <= 0.6 THEN 3 WHEN cd_monetary <= 0.8 THEN 4 ELSE 5 END AS m_score
    FROM ranked
)
SELECT s.customer_key                         AS customer_id,
       c.primary_country,
       s.last_order_date,
       s.recency_days,
       s.frequency,
       ROUND(s.monetary, 2)                   AS monetary,
       s.r_score, s.f_score, s.m_score,
       s.r_score || s.f_score || s.m_score    AS rfm_code,
       CASE
         WHEN s.r_score >= 4 AND s.f_score >= 4 THEN '1 Champions'
         WHEN s.r_score >= 3 AND s.f_score >= 3 THEN '2 Loyal'
         WHEN s.r_score >= 4 AND s.f_score <= 2 THEN '3 New and promising'
         WHEN s.r_score =  3 AND s.f_score <= 2 THEN '4 Needs attention'
         WHEN s.r_score <= 2 AND s.f_score >= 3 THEN '5 At risk'
         WHEN s.r_score =  2 AND s.f_score <= 2 THEN '6 Hibernating'
         ELSE                                        '7 Lost'
       END                                    AS segment
FROM scored AS s
JOIN dim_customer AS c USING (customer_key)
ORDER BY s.monetary DESC;

-- Segment summary (grain: one row per segment) -------------------------------------
DROP TABLE IF EXISTS rpt_bq4_segment_summary;
CREATE TABLE rpt_bq4_segment_summary AS
WITH seg AS (
    SELECT segment,
           COUNT(*)                         AS customers,
           SUM(monetary)                    AS net_revenue,
           AVG(recency_days)                AS avg_recency_days,
           AVG(frequency)                   AS avg_orders,
           AVG(monetary)                    AS avg_net_revenue,
           SUM(monetary <= 0)               AS customers_non_positive_m,
           SUM(m_score = 5)                 AS customers_top_m_quintile
    FROM rpt_bq4_rfm_customers
    GROUP BY segment
)
SELECT segment,
       customers,
       ROUND(100.0 * customers / SUM(customers) OVER (), 2)          AS pct_customers,
       ROUND(net_revenue, 2)                                         AS net_revenue,
       ROUND(100.0 * net_revenue / SUM(net_revenue) OVER (), 2)      AS pct_net_revenue,
       ROUND(avg_recency_days, 0)                                    AS avg_recency_days,
       ROUND(avg_orders, 1)                                          AS avg_orders,
       ROUND(avg_net_revenue, 2)                                     AS avg_net_revenue,
       customers_top_m_quintile,
       customers_non_positive_m,
       CASE segment
         WHEN '1 Champions'         THEN 'Protect: named account contact, early access to new ranges; avoid blanket discounts'
         WHEN '2 Loyal'             THEN 'Grow: cross-sell adjacent ranges, volume-tier offers'
         WHEN '3 New and promising' THEN 'Convert: second-order journey within 30-60 days of first order'
         WHEN '4 Needs attention'   THEN 'Re-engage: personalised range reminder before they lapse'
         WHEN '5 At risk'           THEN 'Win back first: personal outreach, starting with the highest M scores'
         WHEN '6 Hibernating'       THEN 'Low-cost automated reactivation; include in the Sep-Nov seasonal campaign'
         ELSE                            'Deprioritise: low-cost seasonal mailing only'
       END                                                           AS recommended_action,
       CASE segment
         WHEN '5 At risk'           THEN 'High'
         WHEN '1 Champions'         THEN 'High'
         WHEN '3 New and promising' THEN 'High'
         WHEN '2 Loyal'             THEN 'Medium'
         WHEN '4 Needs attention'   THEN 'Medium'
         ELSE                            'Low'
       END                                                           AS crm_priority
FROM seg
ORDER BY segment;

-- R x F grid (grain: one row per r_score x f_score) ----------------------------------
DROP TABLE IF EXISTS rpt_bq4_rf_grid;
CREATE TABLE rpt_bq4_rf_grid AS
SELECT r_score, f_score,
       COUNT(*)                          AS customers,
       ROUND(SUM(monetary), 2)           AS net_revenue,
       ROUND(AVG(monetary), 2)           AS avg_net_revenue,
       MIN(segment)                      AS segment
FROM rpt_bq4_rfm_customers
GROUP BY r_score, f_score
ORDER BY r_score DESC, f_score DESC;

-- Score boundaries, for transparency (grain: one row per measure x score) -----------
DROP TABLE IF EXISTS rpt_bq4_score_boundaries;
CREATE TABLE rpt_bq4_score_boundaries AS
SELECT 'R (days since last order)' AS measure, r_score AS score, COUNT(*) AS customers,
       MIN(recency_days) AS min_value, MAX(recency_days) AS max_value
FROM rpt_bq4_rfm_customers GROUP BY r_score
UNION ALL
SELECT 'F (orders)', f_score, COUNT(*), MIN(frequency), MAX(frequency)
FROM rpt_bq4_rfm_customers GROUP BY f_score
UNION ALL
SELECT 'M (net revenue, GBP)', m_score, COUNT(*), ROUND(MIN(monetary), 2), ROUND(MAX(monetary), 2)
FROM rpt_bq4_rfm_customers GROUP BY m_score
ORDER BY 1, 2;
