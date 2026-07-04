# High Level Design (HLD)
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering / Analytics Engineering |
| **Status** | Approved — Baseline (Gold layer frozen) |
| **Related Documents** | [Business Requirements Document](business_requirements_document.md), [Architecture Decision Record](architecture_decision_record.md), [Entity Relationship Diagram](entity_relationship_diagram.md), [Source-to-Target Mapping](source_to_target_mapping.md) |

---

## 1. Purpose

This document describes the overall architecture of the sales data
warehouse at a level suitable for engineers, architects, and technical
stakeholders who need to understand how data moves from source systems to
the Power BI dashboard, without requiring line-by-line SQL detail (see the
[Low Level Design](low_level_design.md) for that).

## 2. Architectural Style

The platform implements the **Medallion Architecture** — three progressively
refined layers (Bronze, Silver, Gold) inside a single SQL Server database,
using three schemas (`bronze`, `silver`, `gold`) rather than three separate
databases. This was a deliberate choice; see the ADR for the full comparison
against Inmon, Kimball-staging, and Data Vault alternatives.

```
┌─────────────┐     ┌───────────────────────────────────────────────┐     ┌───────────────┐
│   Sources   │     │              SQL Server: DataWarehouse          │     │    Consume     │
│             │     │                                                 │     │                │
│  CRM (CSV)  │────▶│  bronze (raw)  ──▶  silver (cleansed)  ──▶  gold │────▶│  Power BI      │
│  ERP (CSV)  │     │   tables            tables                (views)│     │  Ad-hoc SQL    │
└─────────────┘     └───────────────────────────────────────────────┘     └───────────────┘
```

## 3. Components

| Component | Responsibility | Implementation |
|---|---|---|
| **Source file drop** | CRM/ERP export CSV files staged at a known path | Manual/scheduled file delivery to `datasets/source_crm/`, `datasets/source_erp/` (local reference); `C:\sql\dwh_project\datasets\...` in the BULK INSERT paths |
| **Bronze ingestion** | Raw load, no transformation | `bronze.load_bronze` stored procedure, `BULK INSERT` per table |
| **Silver transformation** | Cleansing, standardization, deduplication, enrichment | `silver.load_silver` stored procedure, T-SQL `INSERT...SELECT` with `CASE`/window functions |
| **Gold semantic layer** | Business-ready star schema | Three T-SQL views computed on read — no separate load step |
| **Data quality validation** | Pre-consumption assurance | `quality_checks_silver.sql`, `quality_checks_gold.sql`, and the automated `tests/` suite |
| **BI consumption** | Reporting and dashboards | Power BI, connected directly to the three `gold` views |

## 4. Data Flow (Narrative)

1. CRM and ERP export their respective entities as CSV files to a known
   location.
2. An operator (or scheduler) executes `EXEC bronze.load_bronze;`, which
   truncates and reloads all six Bronze tables via `BULK INSERT`. No
   business logic is applied here — Bronze is the raw, auditable record.
3. An operator (or scheduler) executes `EXEC silver.load_silver;`, which
   truncates and reloads all six Silver tables, applying: string trimming,
   categorical code standardization, business-key deduplication (most
   recent record wins), derived columns (e.g., product end-date), and
   invalid-value handling (e.g., future birthdates, non-positive prices).
4. The three Gold views compute their result on every query — there is no
   Gold "load" step. `gold.dim_customers` and `gold.dim_products` are built
   from Silver with `LEFT JOIN`s and a `ROW_NUMBER()`-generated surrogate
   key; `gold.fact_sales` is built from Silver's sales details, joined out
   to the two Gold dimensions.
5. Data quality scripts are run against Silver and Gold to validate the
   pipeline before/after any change.
6. Power BI connects to the three Gold views and refreshes on its own
   schedule, independent of the warehouse's own batch cadence (see
   [Power BI Integration](../README.md#17-power-bi-integration)).

Full column-level lineage: [Source-to-Target Mapping](source_to_target_mapping.md).

## 5. Key Design Characteristics

| Characteristic | Description |
|---|---|
| **Load pattern** | Full load (truncate & reload) at Bronze and Silver; Gold is view-based (no load) |
| **Batch orientation** | On-demand/scheduled batch execution via two stored procedures, no streaming |
| **Idempotency** | Re-running `bronze.load_bronze` then `silver.load_silver` from the same source files always produces the same Silver/Gold state — truncate-then-reload guarantees no accumulation of duplicate batches |
| **Surrogate keys** | Generated deterministically via `ROW_NUMBER()` over a stable order (e.g., `cst_id`, `prd_start_dt`/`prd_key`) — stable *within* a given reload, not guaranteed stable *across* reloads if the underlying row set changes (see [Known Limitations](low_level_design.md#known-limitations)) |
| **Historization** | None — the warehouse always reflects the latest snapshot of each entity (explicitly out of scope per BRD) |
| **Error handling** | `TRY...CATCH` wrapping each load procedure, surfacing error message/number/state/line/severity |
| **Data quality** | Two-tier: manual quality-check scripts (developer-facing) + automated pass/fail test suite (`tests/`, CI/operations-facing) |

## 6. Non-Functional Characteristics

| Aspect | Current State | Notes |
|---|---|---|
| **Performance** | Batch completes within a single scheduled window at current data volume | See [Performance Optimization Guide](performance_optimization_guide.md) for scale recommendations |
| **Security** | Schema-level access separation possible (Bronze/Silver restricted to engineering, Gold open to BI/analyst roles) | No credentials committed to source control |
| **Scalability** | Vertical scaling / incremental load redesign is the documented path forward | Not required at current volume |
| **Observability** | `PRINT`-based step timing and row counts today | Structured audit/logging table design is a proposed, optional enhancement (see [ETL Design Document](etl_design.md)) |
| **Maintainability** | Layer separation (Bronze/Silver/Gold) isolates where a data quality issue was introduced vs. resolved | Documented in README §25 (Lessons Learned) |

## 7. Interfaces / Contracts

| Interface | Producer | Consumer | Stability |
|---|---|---|---|
| CSV file layout (CRM/ERP) | Source systems | `bronze.load_bronze` | Assumed stable; schema drift would break `BULK INSERT` |
| Bronze table schema | `bronze.load_bronze` | `silver.load_silver` | Internal, can evolve with coordinated procedure changes |
| Silver table schema | `silver.load_silver` | Gold views | Internal, can evolve with coordinated view changes |
| **Gold view schema** | Gold views | **Power BI** | **Frozen production contract** — see ADR and Data Dictionary |

## 8. What This Document Does Not Cover

- Column-by-column transformation rules — see [Source-to-Target Mapping](source_to_target_mapping.md)
- Physical table DDL — see `scripts/bronze/ddl_bronze.sql`, `scripts/silver/ddl_silver.sql`, `scripts/gold/ddl_gold.sql`
- Detailed procedural logic and control flow — see [Low Level Design](low_level_design.md)
- Rationale for architectural choices — see [Architecture Decision Record](architecture_decision_record.md)


# Low Level Design (LLD)
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering |
| **Status** | Approved — describes implementation as it exists |
| **Related Documents** | [High Level Design](high_level_design.md), [ETL Design Document](etl_design.md), [Source-to-Target Mapping](source_to_target_mapping.md), [Data Dictionary](data_dictionary.md) |

---

## 1. Purpose

Where the HLD describes *what* the system does at a component level, this
document describes *how* each procedure and object is built — control flow,
variable usage, and the specific mechanics behind each transformation.

## 2. `bronze.load_bronze` — Control Flow

```
BEGIN
  SET NOCOUNT ON
  batch_start_time = GETDATE()
  TRY:
    FOR EACH of 6 tables (crm_cust_info, crm_prd_info, crm_sales_details,
                          erp_loc_a101, erp_cust_az12, erp_px_cat_g1v2):
        start_time = GETDATE()
        TRUNCATE TABLE bronze.<table>
        BULK INSERT bronze.<table> FROM '<csv path>'
            WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', TABLOCK)
        end_time = GETDATE()
        row_count = SELECT COUNT(*) FROM bronze.<table>
        PRINT row_count, duration
    batch_end_time = GETDATE()
    PRINT total duration
  CATCH:
    PRINT ERROR_MESSAGE(), ERROR_NUMBER(), ERROR_STATE(), ERROR_LINE(), ERROR_SEVERITY()
END
```

**Notes:**
- Each table's `TRUNCATE` + `BULK INSERT` pair executes independently — there
  is no shared transaction across the six tables (see Known Limitations).
- `TABLOCK` is used to enable minimally-logged bulk load behavior (faster for large files).
- `FIRSTROW = 2` skips the CSV header row.

## 3. `silver.load_silver` — Control Flow

```
BEGIN
  SET NOCOUNT ON
  batch_start_time = GETDATE()
  TRY:
    -- crm_cust_info
    TRUNCATE silver.crm_cust_info
    INSERT INTO silver.crm_cust_info
      SELECT ... FROM (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY cst_id ORDER BY cst_create_date DESC) AS flag_last
        FROM bronze.crm_cust_info WHERE cst_id IS NOT NULL
      ) t WHERE flag_last = 1

    -- crm_prd_info
    TRUNCATE silver.crm_prd_info
    INSERT INTO silver.crm_prd_info
      SELECT ..., LEAD(prd_start_dt) OVER (PARTITION BY prd_key ORDER BY prd_start_dt) - 1 AS prd_end_dt
      FROM bronze.crm_prd_info

    -- crm_sales_details
    TRUNCATE silver.crm_sales_details
    INSERT INTO silver.crm_sales_details
      SELECT ... (date parsing, sales/price recalculation CASE logic) ...
      FROM bronze.crm_sales_details

    -- erp_cust_az12
    TRUNCATE silver.erp_cust_az12
    INSERT INTO silver.erp_cust_az12
      SELECT ... (NAS prefix strip, future-birthdate null, gender standardization) ...
      FROM bronze.erp_cust_az12

    -- erp_loc_a101
    TRUNCATE silver.erp_loc_a101
    INSERT INTO silver.erp_loc_a101
      SELECT ... (hyphen strip, country standardization) ...
      FROM bronze.erp_loc_a101

    -- erp_px_cat_g1v2
    TRUNCATE silver.erp_px_cat_g1v2
    INSERT INTO silver.erp_px_cat_g1v2
      SELECT id, cat, subcat, maintenance  -- pass-through, no transformation
      FROM bronze.erp_px_cat_g1v2

    batch_end_time = GETDATE()
    PRINT total duration
  CATCH:
    PRINT ERROR_MESSAGE(), ERROR_NUMBER(), ERROR_STATE(), ERROR_LINE(), ERROR_SEVERITY()
END
```

For the exact per-column expressions, see
[Source-to-Target Mapping](source_to_target_mapping.md) — this section
describes control flow and sequencing, not the transformation expressions
themselves (to avoid two documents drifting on the same detail).

## 4. Gold View Mechanics

### `gold.dim_customers`

- **Surrogate key generation:** `ROW_NUMBER() OVER (ORDER BY cst_id)` —
  evaluated fresh on every query. Because `cst_id` ordering is stable for a
  given Silver dataset, `customer_key` values are stable *within* a session/
  reload but are **not guaranteed to remain the same value for the same
  customer across different reloads** if the underlying customer set changes
  (e.g., a new customer with a lower `cst_id` is added). See Known
  Limitations.
- **Gender fallback:** evaluated with a `CASE` that prefers CRM's
  `cst_gndr` and falls back to ERP's `erp_cust_az12.gen` only when CRM's
  value is exactly `'n/a'`.
- **Joins:** two independent `LEFT JOIN`s (to `erp_cust_az12` and
  `erp_loc_a101`) on the normalized `cst_key`/`cid`. Both are `LEFT JOIN`s,
  so a customer with no ERP match still appears, with `birthdate`/`country`
  as `NULL`.

### `gold.dim_products`

- **Surrogate key generation:** `ROW_NUMBER() OVER (ORDER BY prd_start_dt, prd_key)`.
- **Filter:** `WHERE pn.prd_end_dt IS NULL` — this is the mechanism that
  excludes superseded product versions; it relies entirely on Silver's
  `LEAD()`-derived `prd_end_dt` being `NULL` only for the current/latest
  version of each `prd_key`.
- **Join:** single `LEFT JOIN` to `erp_px_cat_g1v2` on `cat_id = id`.

### `gold.fact_sales`

- **No surrogate key** — grain is defined by the natural combination of
  `order_number`, `product_key`, `customer_key`.
- **Joins:** two independent `LEFT JOIN`s from `silver.crm_sales_details`
  out to the two Gold dimension views (not to Silver directly) — meaning
  `gold.fact_sales` depends on `gold.dim_products`/`gold.dim_customers`
  already being correctly defined, creating a **view-to-view dependency**
  within the Gold schema itself (not just Silver-to-Gold).

## 5. Object Dependency Graph

```
bronze.crm_cust_info ────────┐
bronze.erp_cust_az12 ─────┐  │
bronze.erp_loc_a101 ────┐ │  │
                         ▼ ▼  ▼
                   silver.crm_cust_info, silver.erp_cust_az12, silver.erp_loc_a101
                         │
                         ▼
                   gold.dim_customers  ───────┐
                                                │
bronze.crm_prd_info ──────┐                    │
bronze.erp_px_cat_g1v2 ─┐ │                    │
                        ▼ ▼                     │
                  silver.crm_prd_info, silver.erp_px_cat_g1v2   │
                        │                                       │
                        ▼                                       │
                  gold.dim_products  ─────────────────────────────┐
                                                                    │
bronze.crm_sales_details ──▶ silver.crm_sales_details ─────────────┼──▶ gold.fact_sales
                                                                    │
                                          (fact_sales depends on both Gold dimensions)
```

**Implication:** `gold.dim_customers` and `gold.dim_products` must resolve
successfully before `gold.fact_sales` can be queried, since it joins against
them directly rather than against Silver. This is transparent to Power BI
(SQL Server resolves the view dependency automatically) but is important to
understand when debugging a `fact_sales` issue — it may originate in a
dimension view, not in `fact_sales` itself.

## 6. Known Limitations

These are documented deliberately rather than silently patched, since any
fix would itself be a behavior change requiring review:

| # | Limitation | Consequence | Would fixing it affect Gold output? |
|---|---|---|---|
| 1 | No `BEGIN TRANSACTION` wraps each load procedure | A mid-batch failure can leave some tables reloaded and others stale relative to them | No — this is an execution-safety fix, not a logic/output change, but must be regression-tested since transaction isolation can subtly change behavior under concurrent access |
| 2 | Surrogate keys (`customer_key`, `product_key`) are not guaranteed stable across reloads if the underlying entity set changes | A customer's `customer_key` value could differ between two reloads even though the customer itself hasn't changed — this would only matter if something external stored a `customer_key` value across reloads (Power BI does not; it re-reads the view each refresh) | Not applicable today since nothing outside the view depends on key stability across reloads — flagged as a latent risk if a future integration ever persists these keys externally |
| 3 | No historization (SCD) — see ADR-004 | Cannot answer "what did this dimension attribute look like as of a past date" | Yes — adding this would require a Gold schema change; explicitly out of scope |
| 4 | No incremental load — see ADR-005 | Load time scales linearly with source file size | Only if changed; not a current limitation at present volume |
| 5 | Outlier detection not implemented — see Data Quality Framework §4 | Statistically unusual values are not flagged today | No — this is a new, additive, informational check when implemented |
| 6 | `gold.fact_sales` depends on both Gold dimension views rather than directly on Silver | A change to either dimension view could unexpectedly affect `fact_sales` if not tested together | No — this is existing, intended behavior; flagged here for engineer awareness, not as something to change |

## 7. What This Document Does Not Cover

- Why these design choices were made — see [Architecture Decision Record](architecture_decision_record.md)
- Column-level business rules — see [Source-to-Target Mapping](source_to_target_mapping.md)
- Data quality validation logic — see [Data Quality Framework](data_quality_framework.md)