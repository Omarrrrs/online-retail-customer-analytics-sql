-- =============================================================================
-- checks/01_model_reconciliation.sql  (Phase 9: validation of layers and joins)
-- Purpose : Prove that no rows or value are lost or duplicated between layers:
--           raw -> staging -> clean -> fact_sales_line -> fact_order, and that every
--           fact row joins to exactly one row of each dimension.
-- Output  : rpt_check_model   grain: one row per check (passed = 1 / 0)
-- Values are summed unrounded and compared after ROUND(.., 2) (sums of REAL numbers).
-- =============================================================================

DROP TABLE IF EXISTS rpt_check_model;
CREATE TABLE rpt_check_model AS
WITH
raw_t   AS (SELECT COUNT(*) AS n, SUM(quantity * price) AS v FROM raw_online_retail),
stg_t   AS (SELECT COUNT(*) AS n, SUM(line_value) AS v FROM stg_lines),
excl_t  AS (SELECT COUNT(*) AS n, SUM(line_value) AS v FROM stg_lines WHERE exclusion_reason IS NOT NULL),
clean_t AS (SELECT COUNT(*) AS n, SUM(line_value) AS v,
                   COUNT(DISTINCT invoice_no) AS invoices FROM clean_lines),
fsl_t   AS (SELECT COUNT(*) AS n, SUM(line_value) AS v FROM fact_sales_line),
fo_t    AS (SELECT COUNT(*) AS n, SUM(order_value) AS v FROM fact_order),
checks(check_id, check_name, expected, actual) AS (
    SELECT 'C01', 'staging rows = raw rows', (SELECT n FROM raw_t), (SELECT n FROM stg_t)
    UNION ALL SELECT 'C02', 'staging value = raw value (GBP)', ROUND((SELECT v FROM raw_t), 2), ROUND((SELECT v FROM stg_t), 2)
    UNION ALL SELECT 'C03', 'clean rows + excluded rows = staging rows',
              (SELECT n FROM stg_t), (SELECT n FROM clean_t) + (SELECT n FROM excl_t)
    UNION ALL SELECT 'C04', 'clean value + excluded value = staging value (GBP)',
              ROUND((SELECT v FROM stg_t), 2), ROUND((SELECT v FROM clean_t) + (SELECT v FROM excl_t), 2)
    UNION ALL SELECT 'C05', 'fact_sales_line rows = clean rows (joins neither drop nor fan out)',
              (SELECT n FROM clean_t), (SELECT n FROM fsl_t)
    UNION ALL SELECT 'C06', 'fact_sales_line value = clean value (GBP)', ROUND((SELECT v FROM clean_t), 2), ROUND((SELECT v FROM fsl_t), 2)
    UNION ALL SELECT 'C07', 'fact_order rows = distinct clean invoices', (SELECT invoices FROM clean_t), (SELECT n FROM fo_t)
    UNION ALL SELECT 'C08', 'fact_order value = fact_sales_line value (GBP)', ROUND((SELECT v FROM fsl_t), 2), ROUND((SELECT v FROM fo_t), 2)
    UNION ALL SELECT 'C09', 'fact lines without a customer dimension row', 0,
              (SELECT COUNT(*) FROM fact_sales_line f LEFT JOIN dim_customer d USING (customer_key) WHERE d.customer_key IS NULL)
    UNION ALL SELECT 'C10', 'fact lines without a product dimension row', 0,
              (SELECT COUNT(*) FROM fact_sales_line f LEFT JOIN dim_product d USING (product_key) WHERE d.product_key IS NULL)
    UNION ALL SELECT 'C11', 'fact lines without a country dimension row', 0,
              (SELECT COUNT(*) FROM fact_sales_line f LEFT JOIN dim_country d USING (country_key) WHERE d.country_key IS NULL)
    UNION ALL SELECT 'C12', 'fact lines without a date dimension row', 0,
              (SELECT COUNT(*) FROM fact_sales_line f LEFT JOIN dim_date d USING (date_key) WHERE d.date_key IS NULL)
    UNION ALL SELECT 'C13', 'duplicate keys in dim_customer', 0,
              (SELECT COUNT(*) - COUNT(DISTINCT customer_key) FROM dim_customer)
    UNION ALL SELECT 'C14', 'duplicate stock codes in dim_product', 0,
              (SELECT COUNT(*) - COUNT(DISTINCT stock_code) FROM dim_product)
    UNION ALL SELECT 'C15', 'invoices with more than one customer, country or type', 0,
              (SELECT COUNT(*) FROM (SELECT invoice_no FROM fact_sales_line GROUP BY invoice_no
                                     HAVING COUNT(DISTINCT customer_key) > 1 OR COUNT(DISTINCT country_key) > 1
                                         OR COUNT(DISTINCT txn_type) > 1))
    UNION ALL SELECT 'C16', 'sale lines with quantity <= 0 or cancellation lines with quantity >= 0', 0,
              (SELECT COUNT(*) FROM fact_sales_line
               WHERE (txn_type = 'sale' AND quantity <= 0) OR (txn_type = 'cancellation' AND quantity >= 0)
                  OR txn_type NOT IN ('sale', 'cancellation'))
    UNION ALL SELECT 'C17', 'lines with unit price <= 0', 0,
              (SELECT COUNT(*) FROM fact_sales_line WHERE unit_price <= 0)
    UNION ALL SELECT 'C18', 'lines dated outside 2009-12-01 .. 2011-12-09', 0,
              (SELECT COUNT(*) FROM fact_sales_line WHERE date_key < 20091201 OR date_key > 20111209)
    UNION ALL SELECT 'C19', 'sheet-overlap rows remaining in clean data', 0,
              (SELECT COUNT(*) FROM stg_lines WHERE exclusion_reason IS NULL AND is_sheet_overlap = 1)
    UNION ALL SELECT 'C20', 'audit trail: final rows_remaining = fact rows',
              (SELECT n FROM fsl_t),
              (SELECT rows_remaining FROM rpt_cleaning_audit ORDER BY rule DESC LIMIT 1)
)
SELECT check_id, check_name, expected, actual,
       CASE WHEN expected = actual THEN 1 ELSE 0 END AS passed
FROM checks
ORDER BY check_id;
