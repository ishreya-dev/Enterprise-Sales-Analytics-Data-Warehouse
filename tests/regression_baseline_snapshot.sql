/*
===============================================================================
Test: Regression Baseline Snapshot
===============================================================================
Purpose:
    Produces a compact fingerprint of the Gold layer's analytical output --
    row counts plus an aggregate checksum per object -- so that any future
    change to Bronze/Silver/Gold SQL (comments, refactors, indexes, error
    handling, etc.) can be proven NOT to have altered what Power BI sees.

    This is NOT a pass/fail test on its own. It is a "before" and "after"
    tool:

      1. Run this script BEFORE making a change. Save the output.
      2. Make your change. Reload the warehouse.
      3. Run this script AFTER the change.
      4. Diff the two outputs -- they must be IDENTICAL.

    This test is READ-ONLY. It does not alter any object.
===============================================================================
*/
SET NOCOUNT ON;

PRINT '===============================================================================';
PRINT 'Gold Layer Regression Baseline Snapshot';
PRINT 'Captured at: ' + CONVERT(NVARCHAR, GETDATE(), 120);
PRINT '===============================================================================';

-----------------------------------------------------------------------------
-- gold.dim_customers fingerprint
-----------------------------------------------------------------------------
SELECT
    'gold.dim_customers' AS gold_object,
    COUNT(*)             AS row_count,
    CHECKSUM_AGG(CHECKSUM(
        customer_key, customer_id, customer_number, first_name, last_name,
        country, marital_status, gender, birthdate, create_date
    ))                    AS aggregate_checksum
FROM gold.dim_customers;

-----------------------------------------------------------------------------
-- gold.dim_products fingerprint
-----------------------------------------------------------------------------
SELECT
    'gold.dim_products' AS gold_object,
    COUNT(*)             AS row_count,
    CHECKSUM_AGG(CHECKSUM(
        product_key, product_id, product_number, product_name, category_id,
        category, subcategory, maintenance, cost, product_line, start_date
    ))                    AS aggregate_checksum
FROM gold.dim_products;

-----------------------------------------------------------------------------
-- gold.fact_sales fingerprint
-----------------------------------------------------------------------------
SELECT
    'gold.fact_sales' AS gold_object,
    COUNT(*)           AS row_count,
    CHECKSUM_AGG(CHECKSUM(
        order_number, product_key, customer_key, order_date, shipping_date,
        due_date, sales_amount, quantity, price
    ))                  AS aggregate_checksum
FROM gold.fact_sales;

-----------------------------------------------------------------------------
-- Aggregate business totals -- an independent cross-check against the
-- checksums above, and the numbers most directly visible on the Power BI
-- dashboard (total sales, total quantity, distinct customers/products)
-----------------------------------------------------------------------------
SELECT
    (SELECT SUM(sales_amount) FROM gold.fact_sales)             AS total_sales_amount,
    (SELECT SUM(quantity) FROM gold.fact_sales)                 AS total_quantity,
    (SELECT COUNT(DISTINCT customer_key) FROM gold.fact_sales)  AS distinct_customers_with_sales,
    (SELECT COUNT(DISTINCT product_key) FROM gold.fact_sales)   AS distinct_products_with_sales,
    (SELECT COUNT(*) FROM gold.dim_customers)                   AS total_customers,
    (SELECT COUNT(*) FROM gold.dim_products)                    AS total_products;

PRINT '===============================================================================';
PRINT 'Snapshot complete. Store this output as the baseline for regression comparison.';
PRINT '===============================================================================';