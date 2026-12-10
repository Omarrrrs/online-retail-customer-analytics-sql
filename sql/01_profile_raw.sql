-- =============================================================================
-- 01_profile_raw.sql  (Phase 3: data understanding and profiling)
-- Question    : What does the raw file contain, and which quality issues must the
--               cleaning plan address before any business question is answered?
-- Input       : raw_online_retail (untouched landing table, 1 row = 1 workbook row)
-- Outputs     : rpt_profile_sheets        grain: one row per source sheet
--               rpt_profile_columns       grain: one row per column x storage type
--               rpt_profile_sheet_overlap grain: one row per sheet (overlap window)
--               rpt_profile_issues        grain: one row per profiling check
--               rpt_profile_stock_codes   grain: one row per non-standard stock code
--               rpt_profile_missing_id_by_month grain: one row per calendar month
-- Filters     : none. Profiling describes the raw data as delivered.
-- =============================================================================

-- 1. Sheet-level overview -------------------------------------------------------
DROP TABLE IF EXISTS rpt_profile_sheets;
CREATE TABLE rpt_profile_sheets AS
SELECT source_sheet,
       COUNT(*)                                   AS rows_loaded,
       MIN(invoice_date)                          AS first_invoice_ts,
       MAX(invoice_date)                          AS last_invoice_ts,
       COUNT(DISTINCT invoice)                    AS distinct_invoices,
       COUNT(DISTINCT customer_id)                AS distinct_customer_ids,
       COUNT(DISTINCT stock_code)                 AS distinct_stock_codes_raw,
       COUNT(DISTINCT country)                    AS distinct_countries
FROM raw_online_retail
GROUP BY source_sheet
ORDER BY source_sheet;

-- 2. Column storage types, NULLs and cardinality --------------------------------
--    typeof() shows how each value was stored in the workbook.
DROP TABLE IF EXISTS rpt_profile_columns;
CREATE TABLE rpt_profile_columns AS
WITH typed AS (
    SELECT 'invoice' AS column_name, typeof(invoice) AS storage_type, invoice AS v FROM raw_online_retail
    UNION ALL SELECT 'stock_code',   typeof(stock_code),   stock_code   FROM raw_online_retail
    UNION ALL SELECT 'description',  typeof(description),  description  FROM raw_online_retail
    UNION ALL SELECT 'quantity',     typeof(quantity),     quantity     FROM raw_online_retail
    UNION ALL SELECT 'invoice_date', typeof(invoice_date), invoice_date FROM raw_online_retail
    UNION ALL SELECT 'price',        typeof(price),        price        FROM raw_online_retail
    UNION ALL SELECT 'customer_id',  typeof(customer_id),  customer_id  FROM raw_online_retail
    UNION ALL SELECT 'country',      typeof(country),      country      FROM raw_online_retail
)
SELECT column_name,
       storage_type,
       COUNT(*)                                            AS n_values,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM raw_online_retail), 3) AS pct_of_rows,
       COUNT(DISTINCT v)                                   AS n_distinct,
       CAST(MIN(v) AS TEXT)                                AS min_value,
       CAST(MAX(v) AS TEXT)                                AS max_value
FROM typed
GROUP BY column_name, storage_type
ORDER BY column_name, storage_type;

-- 3. Overlap between the two sheets ----------------------------------------------
--    Sheet 'Year 2009-2010' ends on 2010-12-09 and 'Year 2010-2011' starts on
--    2010-12-01. The window 2010-12-01 .. 2010-12-09 is compared as multisets of
--    all eight source columns: identical multisets mean the rows are duplicated.
DROP TABLE IF EXISTS rpt_profile_sheet_overlap;
CREATE TABLE rpt_profile_sheet_overlap AS
WITH w AS (
    SELECT * FROM raw_online_retail
    WHERE invoice_date >= '2010-12-01' AND invoice_date < '2010-12-10'
),
g AS (
    SELECT source_sheet, invoice, stock_code, description, quantity, invoice_date,
           price, customer_id, country, COUNT(*) AS n
    FROM w
    GROUP BY 1, 2, 3, 4, 5, 6, 7, 8, 9
),
matched AS (
    SELECT COUNT(*) AS matched_groups, SUM(a.n) AS matched_rows
    FROM g AS a
    JOIN g AS b
      ON  a.source_sheet = 'Year 2009-2010' AND b.source_sheet = 'Year 2010-2011'
      AND a.invoice IS b.invoice AND a.stock_code IS b.stock_code
      AND a.description IS b.description AND a.quantity IS b.quantity
      AND a.invoice_date IS b.invoice_date AND a.price IS b.price
      AND a.customer_id IS b.customer_id AND a.country IS b.country
      AND a.n = b.n
)
SELECT w.source_sheet,
       '2010-12-01 to 2010-12-09'                 AS overlap_window,
       COUNT(*)                                   AS rows_in_window,
       COUNT(DISTINCT w.invoice)                  AS invoices_in_window,
       ROUND(SUM(w.quantity * w.price), 2)        AS value_in_window,
       (SELECT matched_rows FROM matched)         AS rows_identical_in_other_sheet
FROM w
GROUP BY w.source_sheet;

-- 4. Issue checks: one row per check, with row counts and value affected ---------
--    "Value" = SUM(quantity * price) of the affected rows (GBP, signed).
DROP TABLE IF EXISTS rpt_profile_issues;
CREATE TABLE rpt_profile_issues AS
WITH r AS (
    SELECT *,
           CAST(invoice AS TEXT)                        AS invoice_txt,
           UPPER(TRIM(CAST(stock_code AS TEXT)))        AS code_norm,
           quantity * price                             AS line_value
    FROM raw_online_retail
),
dup AS (   -- exact duplicates on all 8 columns within the same sheet
    SELECT source_sheet, invoice, stock_code, description, quantity, invoice_date,
           price, customer_id, country, COUNT(*) AS n
    FROM raw_online_retail
    WHERE NOT (source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10')
    GROUP BY 1, 2, 3, 4, 5, 6, 7, 8, 9
    HAVING COUNT(*) > 1
),
checks AS (
    SELECT 'P01' AS check_id, 'Rows in raw file' AS check_name,
           COUNT(*) AS rows_affected, ROUND(SUM(line_value), 2) AS value_affected FROM r
    UNION ALL
    SELECT 'P02', 'Sheet-overlap rows (Year 2010-2011 sheet, dated 2010-12-01..09)',
           COUNT(*), ROUND(SUM(line_value), 2) FROM r
    WHERE source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10'
    UNION ALL
    SELECT 'P03', 'Missing Customer ID', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE customer_id IS NULL
    UNION ALL
    SELECT 'P04', 'Cancellation lines (Invoice starts with C)', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE invoice_txt LIKE 'C%'
    UNION ALL
    SELECT 'P05', 'Bad-debt adjustment lines (Invoice starts with A)', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE invoice_txt LIKE 'A%'
    UNION ALL
    SELECT 'P06', 'Negative quantity on a non-cancellation invoice', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE quantity < 0 AND invoice_txt NOT LIKE 'C%'
    UNION ALL
    SELECT 'P07', 'Zero price with positive quantity', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE price = 0 AND quantity > 0
    UNION ALL
    SELECT 'P08', 'Negative price', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE price < 0
    UNION ALL
    SELECT 'P09', 'Non-merchandise stock codes (postage, manual, fees, tests, vouchers...)',
           COUNT(*), ROUND(SUM(line_value), 2)
    FROM r
    WHERE code_norm IN ('POST','DOT','C2','C3','M','D','S','B','BANK CHARGES','AMAZONFEE',
                        'CRUK','ADJUST','ADJUST2','TEST001','TEST002','GIFT')
       OR code_norm LIKE 'GIFT_0001_%'
    UNION ALL
    SELECT 'P10', 'Exact duplicate rows within a sheet (extra copies)',
           SUM(n - 1), ROUND(SUM((n - 1) * quantity * price), 2) FROM dup
    UNION ALL
    SELECT 'P11', 'Stock codes stored in lower case (case variants of another code)',
           COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE typeof(stock_code) = 'text' AND CAST(stock_code AS TEXT) <> code_norm
    UNION ALL
    SELECT 'P12', 'Missing Description', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE description IS NULL
    UNION ALL
    SELECT 'P13', 'Description stored as a number', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE typeof(description) = 'integer'
    UNION ALL
    SELECT 'P14', 'Lines with |quantity| >= 10,000', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE ABS(quantity) >= 10000
    UNION ALL
    SELECT 'P15', 'Country = Unspecified or European Community', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE country IN ('Unspecified', 'European Community')
    UNION ALL
    SELECT 'P16', 'Customer IDs linked to more than one country (customers, not rows)',
           COUNT(*), NULL
    FROM (SELECT customer_id FROM r WHERE customer_id IS NOT NULL
          GROUP BY customer_id HAVING COUNT(DISTINCT country) > 1)
    UNION ALL
    SELECT 'P17', 'Invoices with more than one timestamp (invoices, not rows)', COUNT(*), NULL
    FROM (SELECT invoice FROM r GROUP BY invoice HAVING COUNT(DISTINCT invoice_date) > 1)
    UNION ALL
    SELECT 'P18', 'Invoices with more than one Customer ID or Country (invoices, not rows)',
           COUNT(*), NULL
    FROM (SELECT invoice FROM r GROUP BY invoice
          HAVING COUNT(DISTINCT COALESCE(customer_id, -1)) > 1 OR COUNT(DISTINCT country) > 1)
    UNION ALL
    SELECT 'P19', 'Stock codes with more than one Description (codes, not rows)', COUNT(*), NULL
    FROM (SELECT code_norm FROM r WHERE description IS NOT NULL
          GROUP BY code_norm HAVING COUNT(DISTINCT description) > 1)
    UNION ALL
    SELECT 'P20', 'Rows outside 07:00-20:59 local time', COUNT(*), ROUND(SUM(line_value), 2)
    FROM r WHERE CAST(strftime('%H', invoice_date) AS INTEGER) NOT BETWEEN 7 AND 20
    UNION ALL
    SELECT 'P21', 'Stock codes written in more than one letter case (codes, not rows)', COUNT(*), NULL
    FROM (SELECT code_norm FROM r WHERE typeof(stock_code) = 'text'
          GROUP BY code_norm HAVING COUNT(DISTINCT CAST(stock_code AS TEXT)) > 1)

)
SELECT check_id, check_name, rows_affected, value_affected,
       ROUND(100.0 * rows_affected / (SELECT COUNT(*) FROM raw_online_retail), 3) AS pct_of_raw_rows
FROM checks
ORDER BY check_id;

-- 5. Non-standard stock codes (anything that is not 5 digits + optional letters) --
DROP TABLE IF EXISTS rpt_profile_stock_codes;
CREATE TABLE rpt_profile_stock_codes AS
WITH r AS (
    SELECT UPPER(TRIM(CAST(stock_code AS TEXT))) AS code_norm, *
    FROM raw_online_retail
    WHERE NOT (source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10')
)
SELECT code_norm                                        AS stock_code,
       COUNT(*)                                         AS n_rows,
       SUM(CAST(invoice AS TEXT) LIKE 'C%')             AS n_cancellation_rows,
       SUM(customer_id IS NULL)                         AS n_rows_missing_customer,
       ROUND(SUM(quantity * price), 2)                  AS net_value,
       ROUND(MIN(price), 2)                             AS min_price,
       ROUND(MAX(price), 2)                             AS max_price,
       MIN(description)                                 AS example_description
FROM r
WHERE NOT (code_norm GLOB '[0-9][0-9][0-9][0-9][0-9]'
        OR code_norm GLOB '[0-9][0-9][0-9][0-9][0-9][A-Z]'
        OR code_norm GLOB '[0-9][0-9][0-9][0-9][0-9][A-Z][A-Z]')
GROUP BY code_norm
HAVING COUNT(*) >= 3
ORDER BY n_rows DESC;

-- 6. Missing Customer ID by month (is the gap stable or concentrated?) -----------
DROP TABLE IF EXISTS rpt_profile_missing_id_by_month;
CREATE TABLE rpt_profile_missing_id_by_month AS
SELECT substr(invoice_date, 1, 7)                                          AS invoice_month,
       COUNT(*)                                                            AS sales_lines,
       ROUND(100.0 * AVG(customer_id IS NULL), 1)                          AS pct_lines_missing_id,
       ROUND(100.0 * SUM(CASE WHEN customer_id IS NULL THEN quantity * price END)
                   / SUM(quantity * price), 1)                             AS pct_value_missing_id
FROM raw_online_retail
WHERE NOT (source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10')
  AND CAST(invoice AS TEXT) NOT GLOB '[AC]*'
  AND quantity > 0 AND price > 0
GROUP BY 1
ORDER BY 1;

-- 7. Invoices with more than one timestamp: how far apart? ---------------------------
-- Grain: one row. Small gaps suggest an invoice saved across a minute boundary.
DROP TABLE IF EXISTS rpt_profile_invoice_timestamps;
CREATE TABLE rpt_profile_invoice_timestamps AS
WITH g AS (
    SELECT invoice,
           ROUND((julianday(MAX(invoice_date)) - julianday(MIN(invoice_date))) * 1440) AS minutes_apart
    FROM raw_online_retail
    WHERE NOT (source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10')
    GROUP BY invoice
    HAVING COUNT(DISTINCT invoice_date) > 1
)
SELECT COUNT(*)                     AS invoices_with_two_or_more_timestamps,
       SUM(minutes_apart <= 1)      AS within_1_minute,
       MAX(minutes_apart)           AS max_minutes_apart
FROM g;
