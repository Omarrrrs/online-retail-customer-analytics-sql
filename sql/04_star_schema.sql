-- =============================================================================
-- 04_star_schema.sql  (Phase 5: dimensional model)
-- Purpose : Build a star schema on top of clean_lines so that every business
--           question is answered from one consistent, documented model.
--
--   dim_date ----+
--   dim_customer +---< fact_sales_line (grain: one invoice line)
--   dim_product -+         |  (rolled up by invoice)
--   dim_country -+         v
--                      fact_order      (grain: one invoice = one order or one cancellation)
--
-- Keys     : surrogate integer keys on product and country; customer_key = the
--            source Customer ID (already an anonymised integer) with -1 = unknown
--            customer; date_key = YYYYMMDD integer.
-- Cardinality: each dimension -> fact is one-to-many. Every fact row has exactly
--            one row in each dimension (checked in sql/checks/01_model_reconciliation.sql).
-- =============================================================================

-- dim_date: one row per calendar day, 2009-12-01 .. 2011-12-31 ---------------------
DROP TABLE IF EXISTS dim_date;
CREATE TABLE dim_date AS
WITH RECURSIVE days(d) AS (
    SELECT date('2009-12-01')
    UNION ALL
    SELECT date(d, '+1 day') FROM days WHERE d < '2011-12-31'
)
SELECT CAST(strftime('%Y%m%d', d) AS INTEGER)                    AS date_key,
       d                                                         AS full_date,
       CAST(strftime('%Y', d) AS INTEGER)                        AS year,
       CAST(strftime('%m', d) AS INTEGER)                        AS month,
       strftime('%Y-%m', d)                                      AS year_month,
       strftime('%Y', d) || '-Q' || ((CAST(strftime('%m', d) AS INTEGER) + 2) / 3) AS year_quarter,
       CAST(strftime('%w', d) AS INTEGER)                        AS day_of_week,   -- 0 = Sunday
       CASE CAST(strftime('%w', d) AS INTEGER)
            WHEN 0 THEN 'Sun' WHEN 1 THEN 'Mon' WHEN 2 THEN 'Tue' WHEN 3 THEN 'Wed'
            WHEN 4 THEN 'Thu' WHEN 5 THEN 'Fri' ELSE 'Sat' END    AS day_name,
       -- Two complete, comparable 12-month periods (December to November):
       CASE WHEN d < '2010-12-01' THEN 'Y1 (Dec 2009 - Nov 2010)'
            WHEN d < '2011-12-01' THEN 'Y2 (Dec 2010 - Nov 2011)'
            ELSE 'Dec 2011 (partial)' END                         AS analysis_year,
       (d >= '2011-12-01')                                       AS is_partial_month,  -- data ends 2011-12-09
       (d <= '2011-12-09')                                       AS is_in_data_window
FROM days;

CREATE UNIQUE INDEX ix_dim_date_key ON dim_date (date_key);

-- dim_country --------------------------------------------------------------------
DROP TABLE IF EXISTS dim_country;
CREATE TABLE dim_country AS
WITH c AS (SELECT DISTINCT country FROM clean_lines)
SELECT ROW_NUMBER() OVER (ORDER BY country)                      AS country_key,
       country                                                   AS country_name,      -- as in source
       CASE country WHEN 'EIRE' THEN 'Ireland'
                    WHEN 'RSA'  THEN 'South Africa'
                    WHEN 'USA'  THEN 'United States'
                    ELSE country END                             AS country_label,
       CASE
         WHEN country = 'United Kingdom' THEN 'United Kingdom'
         WHEN country IN ('Austria','Belgium','Cyprus','Czech Republic','Denmark','EIRE',
                          'Finland','France','Germany','Greece','Italy','Lithuania','Malta',
                          'Netherlands','Poland','Portugal','Spain','Sweden',
                          'European Community')                   THEN 'EU (2011 members)'
         WHEN country IN ('Switzerland','Norway','Iceland','Channel Islands') THEN 'Other Europe'
         WHEN country = 'Unspecified'                             THEN 'Unknown'
         ELSE 'Rest of world'
       END                                                       AS region
FROM c;

CREATE UNIQUE INDEX ix_dim_country_name ON dim_country (country_name);

-- dim_product: one row per (normalised) stock code -----------------------------------
-- Description: the most frequent description on sale lines (ties -> most recent),
-- because 1,210 codes carry more than one description in the raw file.
DROP TABLE IF EXISTS dim_product;
CREATE TABLE dim_product AS
WITH desc_freq AS (
    SELECT stock_code, description,
           COUNT(*) AS n, MAX(invoice_ts) AS last_seen
    FROM clean_lines
    WHERE description IS NOT NULL
    GROUP BY stock_code, description
),
desc_ranked AS (
    SELECT stock_code, description,
           ROW_NUMBER() OVER (PARTITION BY stock_code ORDER BY n DESC, last_seen DESC) AS rn
    FROM desc_freq
),
codes AS (
    SELECT stock_code,
           MIN(line_category)                                   AS line_category,
           COUNT(DISTINCT description)                          AS n_descriptions,
           MIN(CASE WHEN txn_type = 'sale' THEN invoice_date END) AS first_sale_date,
           MAX(CASE WHEN txn_type = 'sale' THEN invoice_date END) AS last_sale_date
    FROM clean_lines
    GROUP BY stock_code
)
SELECT ROW_NUMBER() OVER (ORDER BY c.stock_code)                AS product_key,
       c.stock_code,
       COALESCE(d.description, '(no description)')              AS description,
       c.line_category,
       c.n_descriptions,
       c.first_sale_date,
       c.last_sale_date
FROM codes AS c
LEFT JOIN desc_ranked AS d ON d.stock_code = c.stock_code AND d.rn = 1;

CREATE UNIQUE INDEX ix_dim_product_code ON dim_product (stock_code);

-- dim_customer: one row per identified customer + one 'unknown' member ------------
-- primary_country: the country on most of the customer's invoices (ties -> most
-- recent), because 13 customers appear under two countries.
DROP TABLE IF EXISTS dim_customer;
CREATE TABLE dim_customer AS
WITH inv AS (
    SELECT customer_id, invoice_no, country, MIN(invoice_ts) AS ts, MIN(txn_type) AS txn_type
    FROM clean_lines
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id, invoice_no, country
),
country_rank AS (
    SELECT customer_id, country,
           ROW_NUMBER() OVER (PARTITION BY customer_id
                              ORDER BY COUNT(*) DESC, MAX(ts) DESC) AS rn
    FROM inv
    GROUP BY customer_id, country
),
summary AS (
    SELECT customer_id,
           COUNT(DISTINCT country)                                     AS n_countries,
           MIN(CASE WHEN txn_type = 'sale' THEN ts END)                AS first_order_ts,
           MAX(CASE WHEN txn_type = 'sale' THEN ts END)                AS last_order_ts,
           COUNT(DISTINCT CASE WHEN txn_type = 'sale' THEN invoice_no END) AS lifetime_orders
    FROM inv
    GROUP BY customer_id
)
SELECT s.customer_id                                  AS customer_key,
       s.customer_id,
       1                                              AS is_identified,
       cr.country                                     AS primary_country,
       s.n_countries,
       s.first_order_ts,
       substr(s.first_order_ts, 1, 7)                 AS cohort_month,      -- NULL if no sale in window
       s.last_order_ts,
       s.lifetime_orders
FROM summary AS s
JOIN country_rank AS cr ON cr.customer_id = s.customer_id AND cr.rn = 1
UNION ALL
SELECT -1, NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL;   -- unknown / unidentified buyer

CREATE UNIQUE INDEX ix_dim_customer_key ON dim_customer (customer_key);

-- fact_sales_line: grain = one clean invoice line ------------------------------------
DROP TABLE IF EXISTS fact_sales_line;
CREATE TABLE fact_sales_line AS
SELECT l.line_id,                                              -- lineage to stg/raw
       l.invoice_no,                                           -- degenerate dimension
       CAST(strftime('%Y%m%d', l.invoice_date) AS INTEGER)     AS date_key,
       COALESCE(l.customer_id, -1)                             AS customer_key,
       p.product_key,
       c.country_key,
       l.txn_type,
       l.line_category,
       l.quantity,
       l.unit_price,
       l.line_value,
       l.invoice_ts,
       l.is_exact_duplicate_copy
FROM clean_lines AS l
JOIN dim_product AS p ON p.stock_code   = l.stock_code
JOIN dim_country AS c ON c.country_name = l.country;

CREATE UNIQUE INDEX ix_fsl_line_id ON fact_sales_line (line_id);
-- Index rationale (documented in docs/methodology.md):
--  * (customer_key, date_key): cohort, RFM and retention queries group by customer
--    and filter by period; this composite index lets SQLite seek by customer and
--    read the period range without scanning a million rows.
--  * (product_key): product concentration and cancellations-by-product joins.
--  * (date_key): monthly trend queries scan contiguous date ranges.
CREATE INDEX ix_fsl_customer_date ON fact_sales_line (customer_key, date_key);
CREATE INDEX ix_fsl_product       ON fact_sales_line (product_key);
CREATE INDEX ix_fsl_date          ON fact_sales_line (date_key);

-- fact_order: grain = one invoice (an order or a cancellation note) ----------------
-- 83 invoices carry two timestamps (a few minutes apart, see
-- results/profile_invoice_timestamps.csv); the earliest is used.
DROP TABLE IF EXISTS fact_order;
CREATE TABLE fact_order AS
SELECT invoice_no,
       MIN(txn_type)                                           AS txn_type,
       MIN(customer_key)                                       AS customer_key,
       MIN(country_key)                                        AS country_key,
       MIN(date_key)                                           AS date_key,
       MIN(invoice_ts)                                         AS invoice_ts,
       COUNT(*)                                                AS n_lines,
       SUM(quantity)                                           AS units,
       SUM(line_value)                                         AS order_value,
       SUM(CASE WHEN line_category = 'product' THEN line_value ELSE 0 END) AS product_value
FROM fact_sales_line
GROUP BY invoice_no;

CREATE UNIQUE INDEX ix_fo_invoice      ON fact_order (invoice_no);
CREATE INDEX ix_fo_customer_ts         ON fact_order (customer_key, invoice_ts);
CREATE INDEX ix_fo_date                ON fact_order (date_key);

-- Convenience view used by the analysis scripts: orders with calendar attributes ---
DROP VIEW IF EXISTS v_order;
CREATE VIEW v_order AS
SELECT o.*, d.year_month, d.analysis_year, d.is_partial_month, d.full_date,
       cu.cohort_month, cu.primary_country, co.country_name, co.region
FROM fact_order AS o
JOIN dim_date     AS d  ON d.date_key      = o.date_key
JOIN dim_customer AS cu ON cu.customer_key = o.customer_key
JOIN dim_country  AS co ON co.country_key  = o.country_key;

ANALYZE main;
