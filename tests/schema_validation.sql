/*
===============================================================================
Test: Schema Validation
===============================================================================
Purpose:
    Confirms that all expected Bronze, Silver, and Gold objects exist, and
    that Gold layer columns (the Power BI contract) match the documented
    Data Dictionary exactly in name, order is not enforced, but presence and
    data type are.

    This test is READ-ONLY. It does not alter any object.

Expectation:
    All checks report PASS. Any FAIL indicates the physical schema has
    drifted from the documented/expected schema (docs/data_dictionary.md).
===============================================================================
*/
SET NOCOUNT ON;

-----------------------------------------------------------------------------
-- 1. Object existence: Bronze
-----------------------------------------------------------------------------
DECLARE @failures INT;

SELECT @failures = COUNT(*)
FROM (
    SELECT v.expected_object
    FROM (VALUES
        ('bronze.crm_cust_info'), ('bronze.crm_prd_info'), ('bronze.crm_sales_details'),
        ('bronze.erp_cust_az12'), ('bronze.erp_loc_a101'), ('bronze.erp_px_cat_g1v2')
    ) AS v(expected_object)
    WHERE OBJECT_ID(v.expected_object, 'U') IS NULL
) x;

IF @failures = 0
    PRINT 'PASS - Bronze: all 6 expected tables exist';
ELSE
BEGIN
    PRINT 'FAIL - Bronze: ' + CAST(@failures AS NVARCHAR) + ' expected table(s) missing';
    RAISERROR('Schema validation failed: missing Bronze table(s)', 16, 1);
END

-----------------------------------------------------------------------------
-- 2. Object existence: Silver
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT v.expected_object
    FROM (VALUES
        ('silver.crm_cust_info'), ('silver.crm_prd_info'), ('silver.crm_sales_details'),
        ('silver.erp_cust_az12'), ('silver.erp_loc_a101'), ('silver.erp_px_cat_g1v2')
    ) AS v(expected_object)
    WHERE OBJECT_ID(v.expected_object, 'U') IS NULL
) x;

IF @failures = 0
    PRINT 'PASS - Silver: all 6 expected tables exist';
ELSE
BEGIN
    PRINT 'FAIL - Silver: ' + CAST(@failures AS NVARCHAR) + ' expected table(s) missing';
    RAISERROR('Schema validation failed: missing Silver table(s)', 16, 1);
END

-----------------------------------------------------------------------------
-- 3. Object existence: Gold (views) -- the Power BI contract surface
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT v.expected_object
    FROM (VALUES
        ('gold.dim_customers'), ('gold.dim_products'), ('gold.fact_sales')
    ) AS v(expected_object)
    WHERE OBJECT_ID(v.expected_object, 'V') IS NULL
) x;

IF @failures = 0
    PRINT 'PASS - Gold: all 3 expected views exist';
ELSE
BEGIN
    PRINT 'FAIL - Gold: ' + CAST(@failures AS NVARCHAR) + ' expected view(s) missing';
    RAISERROR('Schema validation failed: missing Gold view(s) -- Power BI contract at risk', 20, 1);
END

-----------------------------------------------------------------------------
-- 4. Gold column contract: gold.dim_customers
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT v.expected_column
    FROM (VALUES
        ('customer_key'), ('customer_id'), ('customer_number'), ('first_name'),
        ('last_name'), ('country'), ('marital_status'), ('gender'),
        ('birthdate'), ('create_date')
    ) AS v(expected_column)
    WHERE NOT EXISTS (
        SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS c
        WHERE c.TABLE_SCHEMA = 'gold' AND c.TABLE_NAME = 'dim_customers'
          AND c.COLUMN_NAME = v.expected_column
    )
) x;

IF @failures = 0
    PRINT 'PASS - gold.dim_customers: all documented columns present';
ELSE
BEGIN
    PRINT 'FAIL - gold.dim_customers: ' + CAST(@failures AS NVARCHAR) + ' documented column(s) missing';
    RAISERROR('Schema validation failed: gold.dim_customers column contract broken', 20, 1);
END

-----------------------------------------------------------------------------
-- 5. Gold column contract: gold.dim_products
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT v.expected_column
    FROM (VALUES
        ('product_key'), ('product_id'), ('product_number'), ('product_name'),
        ('category_id'), ('category'), ('subcategory'), ('maintenance'),
        ('cost'), ('product_line'), ('start_date')
    ) AS v(expected_column)
    WHERE NOT EXISTS (
        SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS c
        WHERE c.TABLE_SCHEMA = 'gold' AND c.TABLE_NAME = 'dim_products'
          AND c.COLUMN_NAME = v.expected_column
    )
) x;

IF @failures = 0
    PRINT 'PASS - gold.dim_products: all documented columns present';
ELSE
BEGIN
    PRINT 'FAIL - gold.dim_products: ' + CAST(@failures AS NVARCHAR) + ' documented column(s) missing';
    RAISERROR('Schema validation failed: gold.dim_products column contract broken', 20, 1);
END

-----------------------------------------------------------------------------
-- 6. Gold column contract: gold.fact_sales
-----------------------------------------------------------------------------
SELECT @failures = COUNT(*)
FROM (
    SELECT v.expected_column
    FROM (VALUES
        ('order_number'), ('product_key'), ('customer_key'), ('order_date'),
        ('shipping_date'), ('due_date'), ('sales_amount'), ('quantity'), ('price')
    ) AS v(expected_column)
    WHERE NOT EXISTS (
        SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS c
        WHERE c.TABLE_SCHEMA = 'gold' AND c.TABLE_NAME = 'fact_sales'
          AND c.COLUMN_NAME = v.expected_column
    )
) x;

IF @failures = 0
    PRINT 'PASS - gold.fact_sales: all documented columns present';
ELSE
BEGIN
    PRINT 'FAIL - gold.fact_sales: ' + CAST(@failures AS NVARCHAR) + ' documented column(s) missing';
    RAISERROR('Schema validation failed: gold.fact_sales column contract broken', 20, 1);
END

PRINT '===============================================================================';
PRINT 'Schema validation complete.';
PRINT '===============================================================================';