# Source-to-Target Mapping (STM)

Traces every Gold layer column back to its source system field and the exact
transformation applied at each layer boundary. Transformation logic below is
transcribed directly from `proc_load_silver.sql` and `ddl_gold.sql` — it
describes the existing pipeline and introduces no logic changes.

---

## 1. Customer Domain → `gold.dim_customers`

| Source System | Source Field | Bronze | Silver (`silver.crm_cust_info` / `erp_cust_az12` / `erp_loc_a101`) | Transformation Rule | Gold Column |
|---|---|---|---|---|---|
| CRM | `cst_id` | `bronze.crm_cust_info.cst_id` | `cst_id` | Filter `WHERE cst_id IS NOT NULL`; deduplicate via `ROW_NUMBER() OVER (PARTITION BY cst_id ORDER BY cst_create_date DESC)`, keep rank 1 | `customer_id` |
| CRM | `cst_key` | `bronze.crm_cust_info.cst_key` | `cst_key` | Pass-through (post-dedup) | `customer_number` |
| CRM | `cst_firstname` | `bronze.crm_cust_info.cst_firstname` | `cst_firstname` | `TRIM()` | `first_name` |
| CRM | `cst_lastname` | `bronze.crm_cust_info.cst_lastname` | `cst_lastname` | `TRIM()` | `last_name` |
| CRM | `cst_marital_status` | `bronze.crm_cust_info.cst_marital_status` | `cst_marital_status` | `UPPER(TRIM(...))`: `'S'`→`Single`, `'M'`→`Married`, else `n/a` | `marital_status` |
| CRM | `cst_gndr` | `bronze.crm_cust_info.cst_gndr` | `cst_gndr` | `UPPER(TRIM(...))`: `'F'`→`Female`, `'M'`→`Male`, else `n/a`; **Gold** falls back to ERP `gen` if this is `n/a` | `gender` |
| CRM | `cst_create_date` | `bronze.crm_cust_info.cst_create_date` | `cst_create_date` | Pass-through | `create_date` |
| ERP | `cid` | `bronze.erp_cust_az12.cid` | `cid` | Strip leading `NAS` prefix if present | Join key only |
| ERP | `bdate` | `bronze.erp_cust_az12.bdate` | `bdate` | Null out if `bdate > GETDATE()` | `birthdate` |
| ERP | `gen` | `bronze.erp_cust_az12.gen` | `gen` | `UPPER(TRIM(...))`: `F`/`FEMALE`→`Female`, `M`/`MALE`→`Male`, else `n/a` | `gender` (fallback only) |
| ERP | `cid` | `bronze.erp_loc_a101.cid` | `cid` | `REPLACE(cid, '-', '')` | Join key only |
| ERP | `cntry` | `bronze.erp_loc_a101.cntry` | `cntry` | `TRIM()`: `DE`→`Germany`, `US`/`USA`→`United States`, blank/null→`n/a`, else trimmed value | `country` |

**Join logic (Gold):** `silver.crm_cust_info` LEFT JOIN `silver.erp_cust_az12` ON
`cst_key = cid`, LEFT JOIN `silver.erp_loc_a101` ON `cst_key = cid`.
Surrogate key: `ROW_NUMBER() OVER (ORDER BY cst_id)` → `customer_key`.

---

## 2. Product Domain → `gold.dim_products`

| Source System | Source Field | Bronze | Silver (`silver.crm_prd_info` / `erp_px_cat_g1v2`) | Transformation Rule | Gold Column |
|---|---|---|---|---|---|
| CRM | `prd_id` | `bronze.crm_prd_info.prd_id` | `prd_id` | Pass-through | `product_id` |
| CRM | `prd_key` | `bronze.crm_prd_info.prd_key` | `cat_id` | `REPLACE(SUBSTRING(prd_key, 1, 5), '-', '_')` | `category_id` |
| CRM | `prd_key` | `bronze.crm_prd_info.prd_key` | `prd_key` | `SUBSTRING(prd_key, 7, LEN(prd_key))` | `product_number` |
| CRM | `prd_nm` | `bronze.crm_prd_info.prd_nm` | `prd_nm` | Pass-through | `product_name` |
| CRM | `prd_cost` | `bronze.crm_prd_info.prd_cost` | `prd_cost` | `ISNULL(prd_cost, 0)` | `cost` |
| CRM | `prd_line` | `bronze.crm_prd_info.prd_line` | `prd_line` | `UPPER(TRIM(...))`: `M`→`Mountain`, `R`→`Road`, `S`→`Other Sales`, `T`→`Touring`, else `n/a` | `product_line` |
| CRM | `prd_start_dt` | `bronze.crm_prd_info.prd_start_dt` | `prd_start_dt` | `CAST(... AS DATE)` | `start_date` |
| CRM | `prd_start_dt` (next row) | `bronze.crm_prd_info.prd_start_dt` | `prd_end_dt` | `LEAD(prd_start_dt) OVER (PARTITION BY prd_key ORDER BY prd_start_dt) - 1` | Filter only — Gold excludes rows where this is not null |
| ERP | `id` | `bronze.erp_px_cat_g1v2.id` | `id` | Pass-through | Join key only |
| ERP | `cat` | `bronze.erp_px_cat_g1v2.cat` | `cat` | Pass-through | `category` |
| ERP | `subcat` | `bronze.erp_px_cat_g1v2.subcat` | `subcat` | Pass-through | `subcategory` |
| ERP | `maintenance` | `bronze.erp_px_cat_g1v2.maintenance` | `maintenance` | Pass-through | `maintenance` |

**Join logic (Gold):** `silver.crm_prd_info` LEFT JOIN `silver.erp_px_cat_g1v2`
ON `cat_id = id`. Filter: `WHERE prd_end_dt IS NULL` (current products only).
Surrogate key: `ROW_NUMBER() OVER (ORDER BY prd_start_dt, prd_key)` → `product_key`.

---

## 3. Sales Domain → `gold.fact_sales`

| Source System | Source Field | Bronze | Silver (`silver.crm_sales_details`) | Transformation Rule | Gold Column |
|---|---|---|---|---|---|
| CRM | `sls_ord_num` | `bronze.crm_sales_details.sls_ord_num` | `sls_ord_num` | Pass-through | `order_number` |
| CRM | `sls_prd_key` | `bronze.crm_sales_details.sls_prd_key` | `sls_prd_key` | Pass-through; joined to `gold.dim_products.product_number` | `product_key` (via join) |
| CRM | `sls_cust_id` | `bronze.crm_sales_details.sls_cust_id` | `sls_cust_id` | Pass-through; joined to `gold.dim_customers.customer_id` | `customer_key` (via join) |
| CRM | `sls_order_dt` (INT, e.g. `20240115`) | `bronze.crm_sales_details.sls_order_dt` | `sls_order_dt` | Null if `= 0` or `LEN(...) != 8`, else `CAST(CAST(... AS VARCHAR) AS DATE)` | `order_date` |
| CRM | `sls_ship_dt` | `bronze.crm_sales_details.sls_ship_dt` | `sls_ship_dt` | Same rule as `sls_order_dt` | `shipping_date` |
| CRM | `sls_due_dt` | `bronze.crm_sales_details.sls_due_dt` | `sls_due_dt` | Same rule as `sls_order_dt` | `due_date` |
| CRM | `sls_sales` | `bronze.crm_sales_details.sls_sales` | `sls_sales` | If null, ≤ 0, or ≠ `quantity × ABS(price)` → recalculate as `sls_quantity × ABS(sls_price)`; else pass-through | `sales_amount` |
| CRM | `sls_quantity` | `bronze.crm_sales_details.sls_quantity` | `sls_quantity` | Pass-through | `quantity` |
| CRM | `sls_price` | `bronze.crm_sales_details.sls_price` | `sls_price` | If null or ≤ 0 → derive as `sls_sales / NULLIF(sls_quantity, 0)`; else pass-through | `price` |

**Join logic (Gold):** `silver.crm_sales_details` LEFT JOIN `gold.dim_products`
ON `sls_prd_key = product_number`, LEFT JOIN `gold.dim_customers` ON
`sls_cust_id = customer_id`.

---

## Mapping Legend

- **Pass-through** — value copied without modification.
- **Derived** — value computed from one or more other fields.
- **Fallback** — value sourced from a secondary system only when the primary source is missing/unknown.