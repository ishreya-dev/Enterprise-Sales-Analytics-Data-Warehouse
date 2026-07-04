# Data Quality Framework
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering |
| **Status** | Approved — describes checks as implemented, with gaps explicitly flagged |
| **Related Documents** | [ETL Design Document](etl_design.md), `scripts/silver/quality_checks_silver.sql`, `scripts/gold/quality_checks_gold.sql`, `tests/` |

---

## 1. Purpose

This document organizes the warehouse's existing data quality controls —
spread across `quality_checks_silver.sql`, `quality_checks_gold.sql`, and
the automated `tests/` suite — into the ten standard data quality dimensions,
so quality coverage (and gaps) can be assessed at a glance rather than by
reading every script.

## 2. Two-Tier Quality Model

| Tier | Purpose | Location | Feedback style |
|---|---|---|---|
| **Manual quality checks** | Developer-facing, exploratory validation during development | `quality_checks_silver.sql`, `quality_checks_gold.sql` | Returns a result set to inspect ("Expectation: No results") |
| **Automated tests** | Operations/CI-facing, gate-style validation | `tests/*.sql` | `PRINT`s PASS/FAIL and `RAISERROR`s on failure |

Both tiers validate the same underlying rules in most cases; the automated
tier exists so failures can be detected programmatically rather than
requiring a human to read a result set (see `tests/README.md`).

## 3. Coverage by Quality Dimension

| # | Dimension | Definition | Implemented Checks | Layer |
|---|---|---|---|---|
| 1 | **Duplicate Detection** | No unintended repeated records on a business/surrogate key | `quality_checks_silver.sql` (cst_id, prd_id group-by/HAVING); `quality_checks_gold.sql` (customer_key, product_key uniqueness); `tests/null_and_duplicate_validation.sql` | Silver, Gold |
| 2 | **Null Handling** | Required fields are never null; optional fields have documented null semantics | `quality_checks_silver.sql` (cst_id null check); `tests/null_and_duplicate_validation.sql` | Silver |
| 3 | **Invalid Values** | Values fall within an allowed/expected set or range | `quality_checks_silver.sql` (birthdate range, unwanted whitespace); `tests/business_rule_validation.sql` (birthdate range, standardized categorical values) | Silver |
| 4 | **Missing Keys** | Every row that should have a join key does | Covered indirectly via referential integrity checks (a missing key manifests as an orphaned row) | Silver, Gold |
| 5 | **Referential Integrity** | Every fact row resolves to a valid dimension row | `quality_checks_gold.sql` (fact-to-dimension connectivity); `tests/referential_integrity_validation.sql` (extended with informational unmatched-key counts) | Gold |
| 6 | **Business Rule Validation** | Domain-specific rules hold (e.g., sales = quantity × price, dates ordered correctly) | `quality_checks_silver.sql` (sales arithmetic, date ordering); `tests/business_rule_validation.sql` | Silver |
| 7 | **Data Type Validation** | Columns hold values of the expected type/format | Enforced implicitly by table DDL (SQL Server rejects non-conforming inserts) plus `tests/schema_validation.sql` (column existence/contract check) | Bronze, Silver, Gold |
| 8 | **Outlier Detection** | Statistically unusual values are identified for review | **Not currently implemented** — see Gap Analysis (Section 4) | — |
| 9 | **Data Completeness** | Expected volume of data is present; no unexpected mass data loss | `tests/row_count_validation.sql` (non-empty loads, dedup math, Gold-to-Silver row parity) | Bronze, Silver, Gold |
| 10 | **Data Consistency** | The same fact is represented the same way across the pipeline (e.g., standardized codes, consistent aggregation) | `quality_checks_silver.sql` (`SELECT DISTINCT` on categorical columns); `tests/business_rule_validation.sql` (standardization assertions) | Silver |

## 4. Gap Analysis

### Outlier Detection — not currently implemented

**Current state:** No script in this repository checks for statistically
unusual values (e.g., an order with a sales amount many standard deviations
above the mean, or a birthdate that's technically valid but implausible,
such as age > 100).

**Why this is a gap, not an oversight to silently fix:** Outlier detection
requires a judgment call about thresholds (what counts as "unusual") that
should be made deliberately with business input, not inferred and hard-coded
without review.

**Recommended next step (documentation-only for now):** Add an outlier
scan as an **informational** test (prints findings, does not `RAISERROR`)
covering:
- `sales_amount` and `price` values beyond N standard deviations from the mean per product category
- Ages implausibly high (e.g., birthdate implying age > 100) that pass the existing `1924-01-01` floor check but are still worth a human look
- Orders with `shipping_date` far beyond `due_date` (extreme fulfillment delay)

This is proposed as a **new, additive, informational-only** test — it does
not modify any existing check and has zero Gold impact. It is intentionally
not implemented in this pass so that thresholds can be agreed upon rather
than guessed.

### Missing Keys — covered indirectly, not as a standalone dimension

**Current state:** There's no test that explicitly asserts "every source row
has a non-null join key before attempting to join" — this is instead caught
downstream as a referential integrity failure (an orphaned fact row).

**Recommendation:** Acceptable as-is for this pipeline's scale; flagged here
for completeness rather than as an action item, since the downstream
referential integrity check already surfaces the practical consequence.

## 5. Ownership and Cadence

| Activity | When | Owner |
|---|---|---|
| Run `quality_checks_silver.sql` / `quality_checks_gold.sql` | During development, after any SQL change | Data Engineer making the change |
| Run `tests/*.sql` (excluding regression snapshot) | After every load (`bronze.load_bronze` + `silver.load_silver`) | Scheduled job / operator |
| Run `tests/regression_baseline_snapshot.sql` | Before and after any change to Bronze/Silver/Gold SQL | Data Engineer making the change, before requesting review |

## 6. Relationship to Power BI

Every dimension above validates data **before** it reaches Power BI. None of
these checks run inside Power BI itself — they are a pre-consumption gate.
A clean run of all `tests/*.sql` scripts (excluding the informational
regression snapshot) is the recommended minimum bar before considering a
reload "safe" for the dashboard to refresh against.