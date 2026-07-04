# Performance Optimization Guide
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering |
| **Status** | Recommendations only — nothing in this document has been applied |
| **Related Documents** | [Low Level Design](low_level_design.md), [ETL Design Document](etl_design.md) |

---

## 1. Purpose and Ground Rule

This document contains **recommendations only**. None of the indexes,
statistics, or structural changes below have been applied to the schema.
Every recommendation is additive and, by construction, has zero effect on
query *results* — only on how fast those results are produced. Even so,
each should be validated with `tests/regression_baseline_snapshot.sql`
before/after application, per standard practice for any change to a
production database.

## 2. Indexing Recommendations

### 2.1 Silver layer — join/filter columns used by Gold views

| Table | Column(s) | Used By | Recommended Index |
|---|---|---|---|
| `silver.crm_cust_info` | `cst_key` | `gold.dim_customers` joins to `erp_cust_az12.cid`, `erp_loc_a101.cid` | Non-clustered index on `cst_key` |
| `silver.erp_cust_az12` | `cid` | Join target from `dim_customers` | Non-clustered index on `cid` |
| `silver.erp_loc_a101` | `cid` | Join target from `dim_customers` | Non-clustered index on `cid` |
| `silver.crm_prd_info` | `cat_id`, `prd_key`, `prd_end_dt` | `gold.dim_products` join + filter | Non-clustered index on `cat_id`; consider a filtered index `WHERE prd_end_dt IS NULL` to directly support the Gold view's filter |
| `silver.erp_px_cat_g1v2` | `id` | Join target from `dim_products` | Non-clustered index on `id` |
| `silver.crm_sales_details` | `sls_prd_key`, `sls_cust_id` | `gold.fact_sales` joins to `dim_products.product_number`, `dim_customers.customer_id` | Non-clustered indexes on both columns |

### 2.2 Notable candidate: filtered index on `crm_prd_info`

```sql
-- RECOMMENDATION ONLY -- not applied
CREATE NONCLUSTERED INDEX IX_crm_prd_info_current
ON silver.crm_prd_info (prd_key)
WHERE prd_end_dt IS NULL;
```

Since `gold.dim_products` always filters to `prd_end_dt IS NULL`, a filtered
index matching that exact predicate lets SQL Server seek directly to
current-version rows rather than scanning and filtering.

### 2.3 Gold layer

Gold objects are views, not tables — they cannot be indexed directly unless
converted to indexed (materialized) views, which is a larger structural
decision (see ADR-003) and is *not* recommended purely for indexing purposes
alone; index the underlying Silver tables first and re-measure.

## 3. Statistics

- After any full reload (`bronze.load_bronze` + `silver.load_silver`),
  statistics on Silver tables should be current automatically under SQL
  Server's default auto-update-statistics behavior, given the tables are
  fully truncated and reloaded (not incrementally modified).
- If auto-update-statistics is disabled at the database level, add an
  explicit `UPDATE STATISTICS` step at the end of `silver.load_silver` for
  each table — this is additive and does not affect data.

## 4. Query / Execution Plan Review

Recommended review checklist for the three Gold views under representative
Power BI query patterns (e.g., "total sales by country by year"):

1. Confirm `gold.dim_customers`'s two `LEFT JOIN`s use an index seek (not a
   scan) once Section 2.1's indexes exist.
2. Confirm `gold.dim_products`'s filter (`prd_end_dt IS NULL`) uses the
   filtered index from Section 2.2 rather than a full scan + filter.
3. Confirm `gold.fact_sales`'s two `LEFT JOIN`s (to the Gold dimension
   views, not Silver directly — see [LLD §4](low_level_design.md#4-gold-view-mechanics))
   don't force materialization of the full dimension view before joining;
   review the actual execution plan rather than assuming.

This review has not yet been performed against a representative data volume
and is recommended as the next concrete step once indexes are in place.

## 5. Partitioning Strategy (future consideration)

Not currently warranted at present data volume. If `crm_sales_details`
volume grows significantly, table partitioning by `sls_order_dt` (or its
Bronze `YYYYMMDD` integer equivalent) would be the natural strategy,
enabling partition elimination for date-range queries and simplifying
future incremental load logic (see Section 6). This is a **structural
change requiring careful migration planning** — not something to apply
speculatively.

## 6. Incremental Load Strategy (future consideration)

Current design is full truncate/reload (see ADR-005). If incremental load
becomes necessary:

| Option | Requirement | Fit for this pipeline |
|---|---|---|
| Watermark-based (e.g., `WHERE sls_order_dt > @last_load_date`) | Source CSVs would need to reliably represent only new/changed rows, or the load would need to diff against existing Bronze data | Feasible for `crm_sales_details` (append-heavy) but less natural for `crm_cust_info`/`crm_prd_info`, which can have in-place updates to existing records |
| CDC (Change Data Capture) | Requires source system support, which the current CSV-export model does not provide | Not currently feasible given the file-based source integration |
| Merge/upsert (`MERGE` statement) | Requires a reliable business key and either a source-side change timestamp or full-row comparison | Most viable near-term option if incremental load is pursued; would need careful handling of the existing dedup (`ROW_NUMBER()`) and derived-column (`LEAD()`) logic, since both currently assume a full dataset is present in Bronze at transformation time |

**Important:** switching to incremental load is not merely a performance
tweak — it changes the *shape* of the transformation logic (dedup and
`LEAD()`-based end-date derivation both currently operate over the entire
Bronze table each run). Any such change must be validated end-to-end against
`tests/regression_baseline_snapshot.sql` to confirm Gold output is identical
to the full-load result before being considered safe to adopt.

## 7. Caching Opportunities

- **Power BI Import mode** (if not already in use) caches the Gold view
  results inside the Power BI dataset itself, decoupling report performance
  from live warehouse query performance between scheduled refreshes — this
  is a Power BI-side consideration, not a warehouse-side change, and is
  covered further in the Power BI Integration document.
- No warehouse-side caching (e.g., materialized Gold tables) is recommended
  at this time — see ADR-003 for why Gold remains view-based.

## 8. Summary of Recommended Next Steps (in priority order)

1. Apply the indexing recommendations in Section 2 (lowest risk, most direct benefit).
2. Add the filtered index in Section 2.2.
3. Confirm statistics are current post-reload (Section 3).
4. Perform the execution plan review in Section 4 once indexes exist.
5. Revisit partitioning/incremental load (Sections 5–6) only if/when data volume growth makes the current full-load pattern a measured bottleneck — not speculatively.