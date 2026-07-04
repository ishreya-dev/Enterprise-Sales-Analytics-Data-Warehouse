/*
===============================================================================
Test: Business Rule Validation
===============================================================================
Purpose:
    Automates the business-logic portion of quality_checks_silver.sql
    (date ordering, sales arithmetic, standardized values) into pass/fail
    assertions.

    This test is READ-ONLY. It does not alter any object.

Expectation:
    All checks report PASS.
===============================================================================
*/
SET NOCOUNT ON;
DECLARE @failures INT;

-----------------------------------------------------------------------------
-- 1. Product: start date must not be after end date
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.crm_prd_info
WHERE prd_end_dt < prd_start_dt;

IF @failures = 0
    PRINT 'PASS - silver.crm_prd_info: no product has an end date before its start date';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_prd_info: ' + CAST(@failures AS NVARCHAR) + ' product(s) with end date before start date';
    RAISERROR('Business rule validation failed: crm_prd_info date ordering', 16, 1);
END

-----------------------------------------------------------------------------
-- 2. Sales: order date must not be after ship/due dates
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.crm_sales_details
WHERE sls_order_dt > sls_ship_dt
   OR sls_order_dt > sls_due_dt;

IF @failures = 0
    PRINT 'PASS - silver.crm_sales_details: order date never follows shipping/due dates';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_sales_details: ' + CAST(@failures AS NVARCHAR) + ' row(s) with order date after ship/due date';
    RAISERROR('Business rule validation failed: crm_sales_details date ordering', 16, 1);
END

-----------------------------------------------------------------------------
-- 3. Sales: sales_amount must equal quantity * price, and all three must be positive
--    (post-cleansing; this validates the recalculation logic in proc_load_silver
--     actually resolved all inconsistencies)
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.crm_sales_details
WHERE sls_sales != sls_quantity * sls_price
   OR sls_sales IS NULL OR sls_quantity IS NULL OR sls_price IS NULL
   OR sls_sales <= 0 OR sls_quantity <= 0 OR sls_price <= 0;

IF @failures = 0
    PRINT 'PASS - silver.crm_sales_details: sales = quantity * price holds for all rows, all positive';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_sales_details: ' + CAST(@failures AS NVARCHAR) + ' row(s) violate the sales/quantity/price rule';
    RAISERROR('Business rule validation failed: crm_sales_details sales arithmetic', 16, 1);
END

-----------------------------------------------------------------------------
-- 4. Customer: marital_status must be a standardized value only
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.crm_cust_info
WHERE cst_marital_status NOT IN ('Single', 'Married', 'n/a');

IF @failures = 0
    PRINT 'PASS - silver.crm_cust_info.cst_marital_status contains only standardized values';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_cust_info.cst_marital_status: ' + CAST(@failures AS NVARCHAR) + ' non-standardized value(s)';
    RAISERROR('Business rule validation failed: cst_marital_status standardization', 16, 1);
END

-----------------------------------------------------------------------------
-- 5. Customer: gender must be a standardized value only
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.crm_cust_info
WHERE cst_gndr NOT IN ('Male', 'Female', 'n/a');

IF @failures = 0
    PRINT 'PASS - silver.crm_cust_info.cst_gndr contains only standardized values';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_cust_info.cst_gndr: ' + CAST(@failures AS NVARCHAR) + ' non-standardized value(s)';
    RAISERROR('Business rule validation failed: cst_gndr standardization', 16, 1);
END

-----------------------------------------------------------------------------
-- 6. Product: product_line must be a standardized value only
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.crm_prd_info
WHERE prd_line NOT IN ('Mountain', 'Road', 'Other Sales', 'Touring', 'n/a');

IF @failures = 0
    PRINT 'PASS - silver.crm_prd_info.prd_line contains only standardized values';
ELSE
BEGIN
    PRINT 'FAIL - silver.crm_prd_info.prd_line: ' + CAST(@failures AS NVARCHAR) + ' non-standardized value(s)';
    RAISERROR('Business rule validation failed: prd_line standardization', 16, 1);
END

-----------------------------------------------------------------------------
-- 7. Customer: birthdate must not be in the future and not before 1924-01-01
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM silver.erp_cust_az12
WHERE bdate > GETDATE() OR bdate < '1924-01-01';

IF @failures = 0
    PRINT 'PASS - silver.erp_cust_az12.bdate is within expected range';
ELSE
BEGIN
    PRINT 'FAIL - silver.erp_cust_az12.bdate: ' + CAST(@failures AS NVARCHAR) + ' out-of-range value(s)';
    RAISERROR('Business rule validation failed: erp_cust_az12 birthdate range', 16, 1);
END

PRINT '===============================================================================';
PRINT 'Business rule validation complete.';
PRINT '===============================================================================';