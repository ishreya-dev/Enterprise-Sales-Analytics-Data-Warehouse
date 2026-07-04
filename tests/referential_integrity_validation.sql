/*
===============================================================================
Test: Referential Integrity Validation
===============================================================================
Purpose:
    Automates quality_checks_gold.sql's fact-to-dimension connectivity check
    into a pass/fail assertion, plus additional join-key coverage.

    This test is READ-ONLY. It does not alter any object.

Expectation:
    All checks report PASS. Any FAIL indicates orphaned fact rows that will
    render as blank/(unknown) in Power BI visuals sliced by that dimension.
===============================================================================
*/
SET NOCOUNT ON;
DECLARE @failures INT;

-----------------------------------------------------------------------------
-- 1. Every fact_sales row must resolve to a valid customer
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM gold.fact_sales f
LEFT JOIN gold.dim_customers c ON c.customer_key = f.customer_key
WHERE f.customer_key IS NOT NULL AND c.customer_key IS NULL;

IF @failures = 0
    PRINT 'PASS - all non-null gold.fact_sales.customer_key values resolve to gold.dim_customers';
ELSE
BEGIN
    PRINT 'FAIL - ' + CAST(@failures AS NVARCHAR) + ' gold.fact_sales row(s) reference a customer_key not present in gold.dim_customers';
    RAISERROR('Referential integrity failed: fact_sales -> dim_customers', 20, 1);
END

-----------------------------------------------------------------------------
-- 2. Every fact_sales row must resolve to a valid product
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM gold.fact_sales f
LEFT JOIN gold.dim_products p ON p.product_key = f.product_key
WHERE f.product_key IS NOT NULL AND p.product_key IS NULL;

IF @failures = 0
    PRINT 'PASS - all non-null gold.fact_sales.product_key values resolve to gold.dim_products';
ELSE
BEGIN
    PRINT 'FAIL - ' + CAST(@failures AS NVARCHAR) + ' gold.fact_sales row(s) reference a product_key not present in gold.dim_products';
    RAISERROR('Referential integrity failed: fact_sales -> dim_products', 20, 1);
END

-----------------------------------------------------------------------------
-- 3. Coverage check: how many fact rows have a NULL join key at all
--    (informational -- these represent source sales rows that never matched
--    a customer/product during the Silver-to-Gold join; not a hard failure
--    by itself, but worth surfacing as it directly affects Power BI totals
--    when sliced by customer/product)
-----------------------------------------------------------------------------
DECLARE @null_customer_key INT, @null_product_key INT, @total_fact INT;

SELECT @total_fact = COUNT(*) FROM gold.fact_sales;
SELECT @null_customer_key = COUNT(*) FROM gold.fact_sales WHERE customer_key IS NULL;
SELECT @null_product_key = COUNT(*) FROM gold.fact_sales WHERE product_key IS NULL;

PRINT 'INFO - gold.fact_sales total rows: ' + CAST(@total_fact AS NVARCHAR);
PRINT 'INFO - gold.fact_sales rows with NULL customer_key (unmatched customer): ' + CAST(@null_customer_key AS NVARCHAR);
PRINT 'INFO - gold.fact_sales rows with NULL product_key (unmatched product): ' + CAST(@null_product_key AS NVARCHAR);

PRINT '===============================================================================';
PRINT 'Referential integrity validation complete.';
PRINT '===============================================================================';