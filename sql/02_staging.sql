-- =============================================================================
-- 02_staging.sql  (Phase 4/5: typed, standardised and flagged lines)
-- Purpose     : Convert the raw landing table into consistently typed columns and
--               attach one flag per data-quality rule. NO rows are removed here,
--               so every cleaning decision stays visible and auditable.
-- Input       : raw_online_retail
-- Outputs     : ref_stock_code_category  grain: one row per non-merchandise code
--               stg_lines                grain: one row per raw workbook row
-- Standardisation applied (values only, no rows dropped):
--   * invoice -> text; prefix 'C' (cancellation) / 'A' (bad-debt adjustment) split out
--   * stock_code -> trimmed upper-case text (174 codes appear in more than one case,
--     e.g. 15056bl / 15056BL; profile check P21)
--   * description -> trimmed text, empty string -> NULL
--   * customer_id -> INTEGER (NULL when missing; it is never 0 or blank in the file)
-- =============================================================================

-- Reference data: classification of non-merchandise stock codes ------------------
-- Built from the profile of non-standard codes (rpt_profile_stock_codes). Any code
-- not listed here is merchandise ('product'), including the 'DCGS...' items, which
-- carry real product descriptions (party bags, dog collars, etc.).
DROP TABLE IF EXISTS ref_stock_code_category;
CREATE TABLE ref_stock_code_category (
    stock_code    TEXT PRIMARY KEY,
    line_category TEXT NOT NULL,     -- postage | manual | discount | fee_financial | internal | gift_voucher
    customer_facing INTEGER NOT NULL, -- 1 = amount charged/credited to the customer
    rationale     TEXT NOT NULL
);
INSERT INTO ref_stock_code_category VALUES
 ('POST',         'postage',       1, 'POSTAGE: delivery charge billed to the customer'),
 ('DOT',          'postage',       1, 'DOTCOM POSTAGE: delivery charge on web-shop orders'),
 ('C2',           'postage',       1, 'CARRIAGE: delivery charge billed to the customer'),
 ('C3',           'postage',       1, 'Undescribed carriage-style code (one zero-price row)'),
 ('M',            'manual',        1, 'Manual: manual price lines, used both for charges and for credits'),
 ('D',            'discount',      1, 'Discount granted to the customer'),
 ('AMAZONFEE',    'fee_financial', 0, 'AMAZON FEE: marketplace fee paid by the retailer, a cost not a sale'),
 ('BANK CHARGES', 'fee_financial', 0, 'Bank charges: financial cost, not a sale'),
 ('CRUK',         'fee_financial', 0, 'CRUK Commission: charity commission, not a sale'),
 ('B',            'fee_financial', 0, 'Adjust bad debt: accounting write-off, not a sale'),
 ('ADJUST',       'internal',      0, 'Adjustment by staff member: internal accounting correction'),
 ('ADJUST2',      'internal',      0, 'Adjustment by staff member: internal accounting correction'),
 ('S',            'internal',      0, 'SAMPLES: samples, not a sale'),
 ('TEST001',      'internal',      0, 'This is a test product'),
 ('TEST002',      'internal',      0, 'This is a test product'),
 ('GIFT',         'gift_voucher',  0, 'Gift voucher (undescribed)');
-- Gift vouchers gift_0001_10 .. gift_0001_90 are matched with LIKE below.

-- Staging table --------------------------------------------------------------------
DROP TABLE IF EXISTS stg_lines;
CREATE TABLE stg_lines AS
WITH typed AS MATERIALIZED (
    SELECT
        ROW_NUMBER() OVER (ORDER BY source_sheet, source_row)         AS line_id,
        source_sheet,
        source_row,
        CAST(invoice AS TEXT)                                         AS invoice_no,
        CASE WHEN CAST(invoice AS TEXT) GLOB '[A-Z]*'
             THEN substr(CAST(invoice AS TEXT), 1, 1) ELSE '' END      AS invoice_prefix,
        UPPER(TRIM(CAST(stock_code AS TEXT)))                         AS stock_code,
        NULLIF(TRIM(CAST(description AS TEXT)), '')                   AS description,
        CAST(quantity AS INTEGER)                                     AS quantity,
        CAST(price AS REAL)                                           AS unit_price,
        invoice_date                                                  AS invoice_ts,
        date(invoice_date)                                            AS invoice_date,
        substr(invoice_date, 1, 7)                                    AS invoice_month,
        CAST(customer_id AS INTEGER)                                  AS customer_id,
        TRIM(country)                                                 AS country,
        -- rule flags --------------------------------------------------------------
        (source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10') AS is_sheet_overlap,
        -- extra copies of a row identical on all 8 source columns, within the kept sheet rows
        CASE WHEN source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10' THEN 0
             WHEN ROW_NUMBER() OVER (
                      PARTITION BY (source_sheet = 'Year 2010-2011' AND invoice_date < '2010-12-10'),
                                   invoice, stock_code, description, quantity,
                                   invoice_date, price, customer_id, country
                      ORDER BY source_sheet, source_row) > 1 THEN 1
             ELSE 0 END                                               AS is_exact_duplicate_copy
    FROM raw_online_retail
),
categorised AS MATERIALIZED (
    SELECT t.*,
           CASE WHEN t.stock_code LIKE 'GIFT\_0001\_%' ESCAPE '\' THEN 'gift_voucher'
                ELSE COALESCE(c.line_category, 'product') END        AS line_category,
           CASE WHEN t.invoice_prefix = 'C' THEN 'cancellation'
                WHEN t.invoice_prefix = 'A' THEN 'bad_debt_adjustment'
                WHEN t.quantity < 0         THEN 'stock_adjustment'
                ELSE 'sale' END                                       AS txn_type,
           t.quantity * t.unit_price                                  AS line_value
    FROM typed AS t
    LEFT JOIN ref_stock_code_category AS c ON c.stock_code = t.stock_code
),
error_pairs AS (
    -- Order-entry errors: an extreme sale line (quantity >= 10,000 or value >= GBP
    -- 10,000) that the same identified customer fully reverses within one day, with a
    -- cancellation line of exactly the same value on the same stock code or as a
    -- manual ('M') credit. Both sides of each pair are flagged. Such pairs net to zero
    -- but inflate gross sales, cancellations and product revenue if kept.
    SELECT s.line_id AS sale_line_id, c.line_id AS cancel_line_id
    FROM categorised AS s
    JOIN categorised AS c
      ON  c.txn_type = 'cancellation'
      AND c.customer_id = s.customer_id
      AND (c.stock_code = s.stock_code OR c.stock_code = 'M')
      AND ABS(c.line_value + s.line_value) < 0.005
      AND c.invoice_ts >= s.invoice_ts
      AND julianday(c.invoice_ts) - julianday(s.invoice_ts) <= 1
    WHERE s.txn_type = 'sale'
      AND (s.quantity >= 10000 OR s.line_value >= 10000)
      AND s.customer_id IS NOT NULL
      AND s.is_sheet_overlap = 0 AND c.is_sheet_overlap = 0
)
SELECT c.*,
       (c.line_id IN (SELECT sale_line_id FROM error_pairs)
        OR c.line_id IN (SELECT cancel_line_id FROM error_pairs))     AS is_entry_error_pair,
       -- First matching exclusion rule (rules are mutually exclusive by construction).
       CASE
         WHEN c.is_sheet_overlap = 1                         THEN 'R01 sheet-overlap duplicate'
         WHEN c.txn_type = 'bad_debt_adjustment'             THEN 'R02 bad-debt adjustment (A invoice)'
         WHEN c.txn_type = 'stock_adjustment'                THEN 'R03 stock adjustment (negative quantity, not a cancellation)'
         WHEN c.unit_price = 0                               THEN 'R04 zero unit price'
         WHEN c.line_category = 'fee_financial'              THEN 'R05 fees and financial charges'
         WHEN c.line_category = 'internal'                   THEN 'R06 internal adjustments, samples and tests'
         WHEN c.line_category = 'gift_voucher'               THEN 'R07 gift vouchers'
         WHEN c.txn_type = 'cancellation' AND c.quantity > 0 THEN 'R08 cancellation with positive quantity'
         WHEN c.line_id IN (SELECT sale_line_id FROM error_pairs)
           OR c.line_id IN (SELECT cancel_line_id FROM error_pairs)
                                                             THEN 'R09 order-entry error pair'
       END                                                            AS exclusion_reason
FROM categorised AS c;

CREATE UNIQUE INDEX ix_stg_lines_line_id ON stg_lines (line_id);
