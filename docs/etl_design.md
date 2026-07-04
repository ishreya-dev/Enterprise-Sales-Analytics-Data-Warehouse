# ETL Design Document
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering |
| **Status** | Approved — describes the pipeline as implemented |
| **Related Documents** | [High Level Design](high_level_design.md), [Source-to-Target Mapping](source_to_target_mapping.md), [Data Quality Framework](data_quality_framework.md) |

---

## 1. Purpose

This document formalizes the Extract-Transform-Load design already
implemented in `bronze.load_bronze` and `silver.load_silver`, so the *pattern*
is documented independently of the SQL itself — useful for onboarding,
review, and for evaluating any future change against the established design.

## 2. Extraction Design

| Aspect | Design |
|---|---|
| **Method** | Pull extraction — the load procedure reads from a known file path; no push/webhook trigger |
| **Type** | Full extraction — every run reads the complete current CSV file, not a delta |
| **Technique** | `BULK INSERT` directly from CSV into Bronze tables |
| **Source format** | CSV, comma-delimited, header row present (`FIRSTROW = 2`) |
| **Source systems** | CRM (`cust_info.csv`, `prd_info.csv`, `sales_details.csv`), ERP (`CUST_AZ12.csv`, `LOC_A101.csv`, `PX_CAT_G1V2.csv`) |
| **Trigger** | Manual/scheduled execution of `EXEC bronze.load_bronze;` |

**Design rationale:** `BULK INSERT` was chosen over row-by-row `INSERT`
because it loads large CSV files substantially faster by minimizing
per-row logging overhead — appropriate for a full-file extraction pattern.

## 3. Transformation Design

Transformation happens entirely in the Bronze → Silver step
(`silver.load_silver`). Gold does not transform in the traditional
ETL sense — it re-expresses already-cleansed Silver data as a star schema
via views (see ADR-003).

| Transformation Category | Applied To | Technique |
|---|---|---|
| **Deduplication** | `crm_cust_info` | `ROW_NUMBER() OVER (PARTITION BY cst_id ORDER BY cst_create_date DESC)`, keep rank 1 |
| **Standardization** | `cst_marital_status`, `cst_gndr`, `prd_line`, `erp_cust_az12.gen`, `erp_loc_a101.cntry` | `CASE` expressions mapping source codes to business-readable values |
| **Cleansing** | `cst_firstname`, `cst_lastname` | `TRIM()` |
| **Derivation** | `crm_prd_info.cat_id`, `prd_key` split | `SUBSTRING`/`REPLACE` on the composite source key |
| **Derivation (temporal)** | `crm_prd_info.prd_end_dt` | `LEAD(prd_start_dt) OVER (PARTITION BY prd_key ORDER BY prd_start_dt) - 1` |
| **Type/format conversion** | `sls_order_dt`, `sls_ship_dt`, `sls_due_dt` | Integer `YYYYMMDD` parsed to `DATE`, nulled if `0` or not 8 digits |
| **Business rule recalculation** | `sls_sales`, `sls_price` | Recalculate `sales_amount` if missing/inconsistent; derive `price` if missing/invalid |
| **Invalid value handling** | `erp_cust_az12.bdate` | Future birthdates nulled |
| **Key normalization** | `erp_cust_az12.cid`, `erp_loc_a101.cid` | Strip `NAS` prefix / strip hyphens to align with `crm_cust_info.cst_key` |

Full column-level detail: [Source-to-Target Mapping](source_to_target_mapping.md).

**Design rationale — recalculate vs. reject:** Where source sales/price data
is invalid, the design recalculates rather than discards the row. This
maximizes data completeness for reporting (a sales order isn't dropped just
because its price field was corrupted) at the cost of the recalculated value
being an approximation rather than the source system's original figure. This
trade-off is intentional and documented here so it isn't mistaken for a bug.

## 4. Load Design

| Aspect | Design |
|---|---|
| **Bronze load pattern** | Truncate & `BULK INSERT` (full load) |
| **Silver load pattern** | Truncate & `INSERT...SELECT` (full load) |
| **Gold "load"** | None — views compute on read |
| **Idempotency** | Full truncate/reload guarantees the same source files always produce the same result, with no risk of duplicate accumulation across runs |
| **Ordering dependency** | `bronze.load_bronze` **must** complete before `silver.load_silver` is run; `silver.load_silver` **must** complete before Gold views are queried for the latest data |

## 5. Processing Model

- **Batch, not streaming.** Both procedures process the entire dataset in
  one execution; there is no row-by-row or micro-batch streaming path.
- **Sequential, not parallel across layers.** Bronze must fully complete
  before Silver begins, since Silver's transformations read from Bronze.
- **Within-procedure ordering:** each table load within a procedure is
  independent of the others (e.g., `crm_cust_info` does not depend on
  `crm_prd_info` loading first) — they are executed sequentially in the
  current implementation for clarity and straightforward logging, not
  because of a data dependency between them.

## 6. Error Handling Strategy (as implemented)

Both `bronze.load_bronze` and `silver.load_silver` wrap their entire body in
a single `TRY...CATCH` block:

- **On success:** batch start/end timestamps and per-table row counts/durations are printed.
- **On failure:** the `CATCH` block captures `ERROR_MESSAGE()`, `ERROR_NUMBER()`, `ERROR_STATE()`, `ERROR_LINE()`, and `ERROR_SEVERITY()` and prints them.
- **Granularity:** error handling is procedure-wide, not per-table — if the third table's `BULK INSERT` fails, tables loaded before it remain loaded (since each `TRUNCATE`/load pair commits independently; there is no explicit transaction wrapping the whole procedure), but no further tables in that procedure will load.

**Known limitation:** because there is no explicit `BEGIN TRANSACTION` around
the whole procedure, a mid-batch failure leaves the warehouse in a partially
reloaded state (some tables reflect the new batch, later ones still reflect
the previous batch's data, now stale relative to the successfully-reloaded
tables). This is documented as a known limitation rather than silently
fixed, since wrapping the full procedure in a transaction is itself a
behavior change that should be deliberately reviewed (see
[Low Level Design — Known Limitations](low_level_design.md#known-limitations)).

## 7. Logging (current state and proposed enhancement)

**Current state:** `PRINT` statements report batch/step start time, end
time, duration, and (as of the SQL quality pass) row count per table.
This is visible in SSMS/Agent job output but is not queryable or retained
historically.

**Proposed enhancement (design only, not yet integrated):** an ETL audit
table (`bronze.etl_log` / `silver.etl_log`) capturing batch ID, table name,
start time, end time, row count, and status per load, as an **additive**
`INSERT` alongside the existing logic — see the enterprise features design
(planned, tracked in the Implementation Roadmap as H5) for the proposed
table structure.

## 8. What This Document Does Not Cover

- Column-level transformation logic — see [Source-to-Target Mapping](source_to_target_mapping.md)
- Data quality validation approach — see [Data Quality Framework](data_quality_framework.md)
- Why Medallion/full-load/views were chosen over alternatives — see [Architecture Decision Record](architecture_decision_record.md)