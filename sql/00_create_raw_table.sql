-- =============================================================================
-- 00_create_raw_table.sql
-- Purpose     : Landing table for the Online Retail II workbook, loaded as-is.
-- Grain       : one row per row of the source workbook (both sheets).
-- Populated by: src/load_raw.py (the only Python step that touches the data).
-- Notes       :
--   * Source columns are renamed to snake_case only; values are not changed.
--     Invoice -> invoice, StockCode -> stock_code, Description -> description,
--     Quantity -> quantity, InvoiceDate -> invoice_date, Price -> price,
--     Customer ID -> customer_id, Country -> country.
--   * Columns are declared WITHOUT a type on purpose. SQLite then keeps every
--     value with the storage class it had in the workbook (integer, real or
--     text), so profiling can see mixed types (e.g. Invoice is numeric for
--     sales but text for 'C...' cancellations, Customer ID is stored as real).
--   * The single conversion made at load time: Excel date-times are written as
--     ISO-8601 text 'YYYY-MM-DD HH:MM:SS' (SQLite has no date storage class).
--   * source_sheet / source_row keep lineage back to the exact workbook cell row.
-- =============================================================================

DROP TABLE IF EXISTS raw_online_retail;

CREATE TABLE raw_online_retail (
    source_sheet  TEXT    NOT NULL,   -- 'Year 2009-2010' or 'Year 2010-2011'
    source_row    INTEGER NOT NULL,   -- Excel row number (header is row 1)
    invoice,                          -- as stored in the workbook
    stock_code,
    description,
    quantity,
    invoice_date,                     -- ISO-8601 text, converted from Excel date-time
    price,
    customer_id,
    country,
    PRIMARY KEY (source_sheet, source_row)
);

DROP TABLE IF EXISTS meta_raw_load;

CREATE TABLE meta_raw_load (
    source_file      TEXT    NOT NULL,
    source_sha256    TEXT    NOT NULL,
    source_sheet     TEXT    NOT NULL,
    rows_loaded      INTEGER NOT NULL,
    header_as_found  TEXT    NOT NULL
);
