# Error Handling & Logging Strategy
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering |
| **Status** | Approved — Section 2 describes current behavior; Section 4 is a proposed, optional, additive design |
| **Related Documents** | [ETL Design Document](etl_design.md), [Low Level Design](low_level_design.md#6-known-limitations) |

---

## 1. Purpose

Documents how the pipeline currently handles and surfaces errors, and
proposes an optional, purely additive enhancement (structured audit
logging) that a team could adopt later without touching any existing load
logic or Gold output.

## 2. Current Error Handling (as implemented)

| Aspect | Behavior |
|---|---|
| **Scope** | Each of `bronze.load_bronze` and `silver.load_silver` wraps its entire body in one `TRY...CATCH` block |
| **Granularity** | Procedure-wide, not per-table — see [Known Limitation #1](low_level_design.md#6-known-limitations) |
| **On success** | `PRINT` statements report batch/step start time, end time, duration, row count |
| **On failure** | `CATCH` block prints `ERROR_MESSAGE()`, `ERROR_NUMBER()`, `ERROR_STATE()`, `ERROR_LINE()`, `ERROR_SEVERITY()` |
| **Failure propagation** | The procedure completes (does not re-`THROW`) after printing the error — the caller (e.g., a SQL Agent job) sees a successful procedure execution unless it specifically parses `PRINT` output, which most schedulers do not do by default |

**Important current gap:** because the `CATCH` block does not `RAISERROR` or
`THROW`, a calling scheduler (SQL Agent, Azure Data Factory, etc.) will
likely **not** detect the failure as a job failure — it will see the stored
procedure call return successfully. This is worth flagging explicitly.

## 3. Current Logging (as implemented)

- `PRINT`-based, visible only in the session/job output at execution time.
- Not persisted, not queryable after the fact, no historical trend of load
  durations or row counts over time.
- Sufficient for interactive development and manual troubleshooting;
  insufficient for automated monitoring or historical trend analysis.

## 4. Proposed Enhancement: Structured ETL Audit Logging (Design Only)

**This section is a proposal, not an implementation.** It is deliberately
scoped so that adopting it later requires **no change to any existing table,
view, or transformation logic** — only new, additive objects and additive
`INSERT` statements alongside the current `PRINT`s.

### 4.1 Design Principles

1. **Additive only** — new tables, new `INSERT` statements inside existing
   procedures; no existing statement is removed or altered.
2. **No impact on Gold** — these tables live outside `bronze`/`silver`/`gold`
   schemas conceptually (see naming below) and are never joined into any
   Gold view.
3. **Backward compatible** — if this design is never adopted, nothing about
   current behavior changes.

### 4.2 Proposed Table: `audit.etl_batch_log`

One row per procedure execution (a "batch").

| Column | Type | Purpose |
|---|---|---|
| `batch_id` | INT IDENTITY | Surrogate key for the batch |
| `layer` | NVARCHAR(20) | `'bronze'` or `'silver'` |
| `procedure_name` | NVARCHAR(100) | e.g., `bronze.load_bronze` |
| `batch_start_time` | DATETIME2 | |
| `batch_end_time` | DATETIME2 | Null while running |
| `status` | NVARCHAR(20) | `'RUNNING'`, `'SUCCESS'`, `'FAILED'` |
| `error_message` | NVARCHAR(MAX) | Null unless `status = 'FAILED'` |

### 4.3 Proposed Table: `audit.etl_table_log`

One row per table load *within* a batch — this is what would let a future
`RAISERROR`/monitoring layer pinpoint exactly which table failed, addressing
[Known Limitation #1](low_level_design.md#6-known-limitations) (currently,
a failure's blast radius within a procedure isn't individually tracked).

| Column | Type | Purpose |
|---|---|---|
| `table_log_id` | INT IDENTITY | Surrogate key |
| `batch_id` | INT | FK to `audit.etl_batch_log` |
| `table_name` | NVARCHAR(100) | e.g., `bronze.crm_cust_info` |
| `start_time` | DATETIME2 | |
| `end_time` | DATETIME2 | |
| `row_count` | INT | Row count after load |
| `status` | NVARCHAR(20) | `'SUCCESS'` or `'FAILED'` |
| `error_message` | NVARCHAR(MAX) | Null unless failed |

### 4.4 Proposed Table: `audit.etl_error_log`

Optional, denormalized error detail table if richer error capture than
`etl_batch_log.error_message` is desired later (error number, state, line,
severity as separate queryable columns rather than embedded in one message
string).

| Column | Type | Purpose |
|---|---|---|
| `error_log_id` | INT IDENTITY | Surrogate key |
| `batch_id` | INT | FK to `audit.etl_batch_log` |
| `error_number` | INT | `ERROR_NUMBER()` |
| `error_severity` | INT | `ERROR_SEVERITY()` |
| `error_state` | INT | `ERROR_STATE()` |
| `error_line` | INT | `ERROR_LINE()` |
| `error_message` | NVARCHAR(MAX) | `ERROR_MESSAGE()` |
| `logged_at` | DATETIME2 | |

### 4.5 How Adoption Would Work (if approved)

1. Create an `audit` schema and the three tables above — zero impact on
   existing schemas.
2. Add one `INSERT INTO audit.etl_batch_log` at the start and end of each
   procedure, and one `INSERT INTO audit.etl_table_log` alongside each
   existing row-count `PRINT` — purely additive statements alongside, not
   replacing, the current logic.
3. Optionally, add a `THROW;` or `RAISERROR(..., 16, 1)` at the end of the
   `CATCH` block so schedulers correctly detect failures (addresses the gap
   in Section 2) — **this changes error propagation behavior and should be
   explicitly approved**, since some existing manual workflows may currently
   rely on the procedure "succeeding" even after a printed error.
4. Validate with `tests/regression_baseline_snapshot.sql` that Gold output
   is unaffected (expected: no difference, since none of this touches
   Bronze/Silver/Gold table contents).

### 4.6 Explicitly Out of Scope for This Design

- A monitoring dashboard consuming these tables (tracked separately as a Low
  priority backlog item)
- Automated alerting (email/Teams/Slack) on failure — a natural next step
  once the tables exist, but not designed here
- Retention/purge policy for the audit tables themselves — should be decided
  alongside adoption, not before

## 5. Escalation Guidance (current, manual process)

| Failure Type | Current Detection | Recommended Response |
|---|---|---|
| `BULK INSERT` fails (e.g., file missing/locked) | Operator reads `PRINT` output in SSMS/Agent job history | Verify source file exists at the expected path and is not locked; re-run `bronze.load_bronze` |
| Silver transformation error (e.g., unexpected NULL breaking a CAST) | Operator reads `PRINT` output | Identify the failing table from the last successful `PRINT` line; investigate the corresponding Bronze data |
| Data quality test failure (`tests/*.sql`) | `RAISERROR` from the test script itself | Do not proceed to Power BI refresh; investigate per the failing rule's entry in [Data Validation Rules](data_validation_rules.md) |

## 6. What This Document Does Not Cover

- The data quality rules themselves — see [Data Validation Rules](data_validation_rules.md)
- Monitoring dashboard design — tracked as a separate, lower-priority backlog item