-- =============================================================================
-- checks/02_analysis_checks.sql  (Phase 9: internal consistency of the results)
-- Purpose : Every business-question output must reconcile with the fact tables
--           and with the other outputs (same totals, same populations).
-- Output  : rpt_check_analysis   grain: one row per check (passed = 1 / 0)
-- Tolerance: counts must match exactly; GBP checks pass within 0.50 because
--           some outputs are sums of values already rounded to pence.
-- =============================================================================

DROP TABLE IF EXISTS rpt_check_analysis;
CREATE TABLE rpt_check_analysis AS
WITH
fact_total AS (SELECT ROUND(SUM(line_value), 2) AS v FROM fact_sales_line),
year_total AS (
    SELECT d.analysis_year, ROUND(SUM(f.line_value), 2) AS v
    FROM fact_sales_line AS f JOIN dim_date AS d USING (date_key)
    GROUP BY d.analysis_year
),
checks(check_id, check_name, expected, actual) AS (
    SELECT 'A01', 'BQ1 sum of monthly net revenue = fact total (GBP)',
           (SELECT v FROM fact_total), (SELECT ROUND(SUM(net_revenue), 2) FROM rpt_bq1_monthly)
    UNION ALL
    SELECT 'A02', 'BQ1 identified + unidentified = net revenue, every month (months failing)',
           0, (SELECT COUNT(*) FROM rpt_bq1_monthly
               WHERE ABS(net_revenue_identified + net_revenue_unidentified - net_revenue) > 0.02)
    UNION ALL
    SELECT 'A03', 'BQ1 decomposition Y2 net revenue = fact Y2 total (GBP)',
           (SELECT v FROM year_total WHERE analysis_year LIKE 'Y2%'),
           (SELECT y2_value FROM rpt_bq1_driver_decomposition WHERE sort_order = 1)
    UNION ALL
    SELECT 'A04', 'BQ1 log-point drivers add up to identified revenue change (x100, rounded)',
           (SELECT ROUND(log_points, 0) FROM rpt_bq1_driver_decomposition WHERE sort_order = 3),
           (SELECT ROUND(SUM(log_points), 0) FROM rpt_bq1_driver_decomposition WHERE sort_order IN (4, 5, 6))
    UNION ALL
    SELECT 'A05', 'BQ1 revenue bridge total = net revenue, all periods (GBP)',
           (SELECT v FROM fact_total),
           (SELECT ROUND(SUM(value_gbp), 2) FROM rpt_bq1_revenue_bridge WHERE step = 6)
    UNION ALL
    SELECT 'A06', 'BQ2 month-0 retention is 100% for every cohort (cohorts failing)',
           0, (SELECT COUNT(*) FROM rpt_bq2_cohort_retention WHERE months_since_first = 0 AND retention_pct <> 100)
    UNION ALL
    SELECT 'A07', 'BQ2 cohort sizes sum to customers first seen by 2011-11',
           (SELECT COUNT(*) FROM dim_customer WHERE cohort_month <= '2011-11'),
           (SELECT SUM(cohort_size) FROM rpt_bq2_cohort_retention WHERE months_since_first = 0)
    UNION ALL
    SELECT 'A08', 'BQ2 Y2 revenue by origin = BQ3 Y2 identified customer revenue (GBP)',
           (SELECT net_revenue FROM rpt_bq3_concentration_summary
            WHERE entity = 'customers' AND analysis_year LIKE 'Y2%'),
           (SELECT ROUND(SUM(net_revenue), 2) FROM rpt_bq2_y2_revenue_by_origin)
    UNION ALL
    SELECT 'A09', 'BQ3 Pareto curve reaches 100% at 100% of customers (periods failing)',
           0, (SELECT COUNT(*) FROM rpt_bq3_customer_pareto
               WHERE pct_of_customers = 100 AND ABS(cum_pct_of_net_revenue - 100) > 0.001)
    UNION ALL
    SELECT 'A10', 'BQ4 RFM customers = identified customers with >= 1 order',
           (SELECT COUNT(*) FROM dim_customer WHERE lifetime_orders > 0),
           (SELECT COUNT(*) FROM rpt_bq4_rfm_customers)
    UNION ALL
    SELECT 'A11', 'BQ4 segment customers sum to RFM customers',
           (SELECT COUNT(*) FROM rpt_bq4_rfm_customers),
           (SELECT SUM(customers) FROM rpt_bq4_segment_summary)
    UNION ALL
    SELECT 'A12', 'BQ4 segment revenue = identified net revenue of buyers, full period (GBP)',
           (SELECT ROUND(SUM(f.line_value), 2) FROM fact_sales_line AS f
            JOIN dim_customer AS c USING (customer_key) WHERE c.lifetime_orders > 0),
           (SELECT ROUND(SUM(net_revenue), 2) FROM rpt_bq4_segment_summary)
    UNION ALL
    SELECT 'A13', 'BQ5 gross sales - cancellations = net revenue, Y2 (GBP)',
           (SELECT v FROM year_total WHERE analysis_year LIKE 'Y2%'),
           (SELECT ROUND(gross_sales - cancellation_value, 2) FROM rpt_bq5_summary WHERE analysis_year LIKE 'Y2%')
    UNION ALL
    SELECT 'A14', 'BQ6 region revenue sums to Y2 net revenue (GBP)',
           (SELECT v FROM year_total WHERE analysis_year LIKE 'Y2%'),
           (SELECT ROUND(SUM(net_revenue_y2), 2) FROM rpt_bq6_region_summary)
    UNION ALL
    SELECT 'A15', 'BQ6 UK + international + unknown Y1 customers = BQ2 Y1 base',
           (SELECT base_customers FROM rpt_bq2_retention_summary WHERE metric = 'Y1 -> Y2 customer retention'),
           (SELECT SUM(customers_y1) FROM rpt_bq6_region_summary)
)
SELECT check_id, check_name, expected, actual,
       CASE WHEN ABS(expected - actual) < 0.5 THEN 1 ELSE 0 END AS passed
FROM checks
ORDER BY check_id;
