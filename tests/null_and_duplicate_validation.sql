/*
===============================================================================
Test: Null & Duplicate Validation
===============================================================================
Purpose:
    Automates the null/duplicate portion of quality_checks_silver.sql and
    quality_checks_gold.sql into pass/fail assertions.

    This test is READ-ONLY. It does not alter any object.

Expectation:
    All checks report PASS. Any FAIL indicates a broken primary/surrogate key,
    which would corrupt every downstream join and Power BI relationship.
===============================================================================
*/
SET NOCOUNT ON;
DECLARE @failures INT;

-----------------------------------------------------------------------------
-- 1. silver.crm_cust_info: cst_id must be non-null and unique
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT cst_id FROM silver.crm_cust_info
    GROUP BY cst_id
    HAVING COUNT(*) > 1 OR cst_id IS NULL
) x;

IF @failures = 0
    PRINT 'PASS - silver.crm_cust_info.cst_id is non-null and unique';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_cust_info.cst_id: ' + CAST(@failures AS NVARCHAR) + ' null/duplicate value(s)';
    RAISERROR('Null/duplicate validation failed: silver.crm_cust_info.cst_id', 16, 1);
END

-----------------------------------------------------------------------------
-- 2. silver.crm_prd_info: prd_id must be non-null and unique
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT prd_id FROM silver.crm_prd_info
    GROUP BY prd_id
    HAVING COUNT(*) > 1 OR prd_id IS NULL
) x;

IF @failures = 0
    PRINT 'PASS - silver.crm_prd_info.prd_id is non-null and unique';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_prd_info.prd_id: ' + CAST(@failures AS NVARCHAR) + ' null/duplicate value(s)';
    RAISERROR('Null/duplicate validation failed: silver.crm_prd_info.prd_id', 16, 1);
END

-----------------------------------------------------------------------------
-- 3. gold.dim_customers: customer_key (surrogate) must be unique
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT customer_key FROM gold.dim_customers
    GROUP BY customer_key
    HAVING COUNT(*) > 1
) x;

IF @failures = 0
    PRINT 'PASS - gold.dim_customers.customer_key is unique';
ELSE
BEGIN
    PRINT 'FAIL - gold.dim_customers.customer_key: ' + CAST(@failures AS NVARCHAR) + ' duplicate value(s)';
    RAISERROR('Null/duplicate validation failed: gold.dim_customers.customer_key -- Power BI relationship at risk', 20, 1);
END

-----------------------------------------------------------------------------
-- 4. gold.dim_products: product_key (surrogate) must be unique
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT product_key FROM gold.dim_products
    GROUP BY product_key
    HAVING COUNT(*) > 1
) x;

IF @failures = 0
    PRINT 'PASS - gold.dim_products.product_key is unique';
ELSE
BEGIN
    PRINT 'FAIL - gold.dim_products.product_key: ' + CAST(@failures AS NVARCHAR) + ' duplicate value(s)';
    RAISERROR('Null/duplicate validation failed: gold.dim_products.product_key -- Power BI relationship at risk', 20, 1);
END

-----------------------------------------------------------------------------
-- 5. silver.crm_cust_info: no unwanted whitespace on business key
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.crm_cust_info
WHERE cst_key != TRIM(cst_key);

IF @failures = 0
    PRINT 'PASS - silver.crm_cust_info.cst_key has no unwanted whitespace';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_cust_info.cst_key: ' + CAST(@failures AS NVARCHAR) + ' value(s) with unwanted whitespace';
    RAISERROR('Null/duplicate validation failed: silver.crm_cust_info.cst_key whitespace', 16, 1);
END

PRINT '===============================================================================';
PRINT 'Null & duplicate validation complete.';
PRINT '===============================================================================';