/*
===============================================================================
Test: Row Count Validation
===============================================================================
Purpose:
    Confirms each load produced data (non-empty) and that Silver row counts
    are consistent with expected transformation behavior relative to Bronze
    (e.g., dedup on crm_cust_info should reduce or maintain row count, never
    silently produce zero rows when Bronze has data).

    This test is READ-ONLY. It does not alter any object.

Expectation:
    All checks report PASS.
===============================================================================
*/
SET NOCOUNT ON;
DECLARE @bronze_count INT, @silver_count INT, @gold_count INT;

-----------------------------------------------------------------------------
-- 1. Non-empty load checks (Bronze)
-----------------------------------------------------------------------------
IF (SELECT COUNT(*) FROM bronze.crm_cust_info) = 0
BEGIN
    PRINT 'FAIL - bronze.crm_cust_info is empty';
    RAISERROR('Row count validation failed: bronze.crm_cust_info empty', 16, 1);
END
ELSE PRINT 'PASS - bronze.crm_cust_info has rows';

IF (SELECT COUNT(*) FROM bronze.crm_prd_info) = 0
BEGIN
    PRINT 'FAIL - bronze.crm_prd_info is empty';
    RAISERROR('Row count validation failed: bronze.crm_prd_info empty', 16, 1);
END
ELSE PRINT 'PASS - bronze.crm_prd_info has rows';

IF (SELECT COUNT(*) FROM bronze.crm_sales_details) = 0
BEGIN
    PRINT 'FAIL - bronze.crm_sales_details is empty';
    RAISERROR('Row count validation failed: bronze.crm_sales_details empty', 16, 1);
END
ELSE PRINT 'PASS - bronze.crm_sales_details has rows';

-----------------------------------------------------------------------------
-- 2. Silver should never be empty when Bronze has data
-----------------------------------------------------------------------------
SELECT @bronze_count = COUNT(*) FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL;
SELECT @silver_count = COUNT(*) FROM silver.crm_cust_info;

IF @silver_count = 0 AND @bronze_count > 0
BEGIN
    PRINT 'FAIL - silver.crm_cust_info is empty despite Bronze having valid rows';
    RAISERROR('Row count validation failed: silver.crm_cust_info unexpectedly empty', 16, 1);
END
ELSE
    PRINT 'PASS - silver.crm_cust_info row count (' + CAST(@silver_count AS NVARCHAR) + ') consistent with Bronze non-null customer IDs (' + CAST(@bronze_count AS NVARCHAR) + ')';

-- Silver customer count should equal distinct non-null cst_id in Bronze
-- (dedup keeps exactly one row per cst_id)
IF @silver_count <> (SELECT COUNT(DISTINCT cst_id) FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL)
BEGIN
    PRINT 'FAIL - silver.crm_cust_info row count does not equal distinct customer IDs in Bronze';
    RAISERROR('Row count validation failed: dedup logic may not be behaving as documented', 16, 1);
END
ELSE
    PRINT 'PASS - silver.crm_cust_info row count exactly matches distinct customer count in Bronze (dedup behaving as documented)';

-----------------------------------------------------------------------------
-- 3. Gold view row counts are non-zero when Silver has data
-----------------------------------------------------------------------------
SELECT @gold_count = COUNT(*) FROM gold.dim_customers;
IF @gold_count = 0 AND (SELECT COUNT(*) FROM silver.crm_cust_info) > 0
BEGIN
    PRINT 'FAIL - gold.dim_customers is empty despite Silver having data';
    RAISERROR('Row count validation failed: gold.dim_customers unexpectedly empty', 16, 1);
END
ELSE
    PRINT 'PASS - gold.dim_customers row count: ' + CAST(@gold_count AS NVARCHAR);

SELECT @gold_count = COUNT(*) FROM gold.dim_products;
IF @gold_count = 0 AND (SELECT COUNT(*) FROM silver.crm_prd_info WHERE prd_end_dt IS NULL) > 0
BEGIN
    PRINT 'FAIL - gold.dim_products is empty despite Silver having active products';
    RAISERROR('Row count validation failed: gold.dim_products unexpectedly empty', 16, 1);
END
ELSE
    PRINT 'PASS - gold.dim_products row count: ' + CAST(@gold_count AS NVARCHAR);

SELECT @gold_count = COUNT(*) FROM gold.fact_sales;
IF @gold_count = 0 AND (SELECT COUNT(*) FROM silver.crm_sales_details) > 0
BEGIN
    PRINT 'FAIL - gold.fact_sales is empty despite Silver having sales data';
    RAISERROR('Row count validation failed: gold.fact_sales unexpectedly empty', 16, 1);
END
ELSE
    PRINT 'PASS - gold.fact_sales row count: ' + CAST(@gold_count AS NVARCHAR);

-----------------------------------------------------------------------------
-- 4. Gold fact_sales row count should equal Silver sales_details row count
--    (Gold applies LEFT JOINs only -- no filtering -- so counts must match 1:1)
-----------------------------------------------------------------------------
DECLARE @silver_sales_count INT;
SELECT @silver_sales_count = COUNT(*) FROM silver.crm_sales_details;
SELECT @gold_count = COUNT(*) FROM gold.fact_sales;

IF @gold_count <> @silver_sales_count
BEGIN
    PRINT 'FAIL - gold.fact_sales row count (' + CAST(@gold_count AS NVARCHAR) +
          ') does not match silver.crm_sales_details row count (' + CAST(@silver_sales_count AS NVARCHAR) + ')';
    RAISERROR('Row count validation failed: fact_sales should be a 1:1 pass-through of Silver sales rows (LEFT JOIN only, no filtering)', 20, 1);
END
ELSE
    PRINT 'PASS - gold.fact_sales row count matches silver.crm_sales_details exactly (' + CAST(@gold_count AS NVARCHAR) + ' rows)';

PRINT '===============================================================================';
PRINT 'Row count validation complete.';
PRINT '===============================================================================';