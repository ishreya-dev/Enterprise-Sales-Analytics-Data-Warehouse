# Automated Test Suite

This folder contains **automated, pass/fail** validation scripts that
complement — and do not replace — the manual quality-check scripts already in
`scripts/silver/quality_checks_silver.sql` and `scripts/gold/quality_checks_gold.sql`
(also mirrored here for convenience).

## Why these exist alongside the quality checks

The original `quality_checks_*.sql` scripts return **result sets to inspect
manually** ("Expectation: No results"). That's useful during development, but
it doesn't fail loudly in an automated pipeline. Every script in this folder
wraps the same underlying logic (plus additional coverage) in a
**`PRINT` + `RAISERROR`** pattern: each test prints `PASS` or `FAIL` with a
violation count, and raises an error on failure so a CI job, Agent job, or SQL
Agent step can detect and halt on regressions.

**No script in this folder modifies any Bronze, Silver, or Gold object.**
Everything here is read-only validation.

## Test Inventory

| Script | Validates | Layer(s) |
|---|---|---|
| `01_schema_validation.sql` | Expected tables/views and columns exist with expected data types | Bronze, Silver, Gold |
| `02_row_count_validation.sql` | Non-empty loads; Silver row counts are sane relative to Bronze; no unexpected mass row loss | Bronze → Silver |
| `03_null_and_duplicate_validation.sql` | Primary/business key nullability and uniqueness | Silver, Gold |
| `04_referential_integrity_validation.sql` | Every fact row resolves to a valid customer and product | Gold |
| `05_business_rule_validation.sql` | Sales-arithmetic consistency, valid date ordering, standardized categorical values | Silver |
| `06_regression_baseline_snapshot.sql` | Captures a fingerprint of Gold output (row counts + checksums) to diff before/after any pipeline change | Gold |

## How to Run

Run scripts individually in SSMS/Azure Data Studio against the `DataWarehouse`
database, **after** `EXEC bronze.load_bronze;` and `EXEC silver.load_silver;`
have completed successfully.

```sql
:r 01_schema_validation.sql
:r 02_row_count_validation.sql
:r 03_null_and_duplicate_validation.sql
:r 04_referential_integrity_validation.sql
:r 05_business_rule_validation.sql
```

Or execute sequentially via `sqlcmd`:

```
sqlcmd -S <server> -d DataWarehouse -i 01_schema_validation.sql
sqlcmd -S <server> -d DataWarehouse -i 02_row_count_validation.sql
sqlcmd -S <server> -d DataWarehouse -i 03_null_and_duplicate_validation.sql
sqlcmd -S <server> -d DataWarehouse -i 04_referential_integrity_validation.sql
sqlcmd -S <server> -d DataWarehouse -i 05_business_rule_validation.sql
```

A non-zero `sqlcmd` exit code indicates at least one `RAISERROR` fired, i.e.
at least one test failed.

## Regression Testing Workflow

`06_regression_baseline_snapshot.sql` is used differently from the others —
it doesn't assert pass/fail on its own. Instead:

1. **Before** making any change to Bronze/Silver/Gold SQL objects, run it and
   save the output (row counts + checksum per Gold object) as your baseline.
2. Make your change (e.g., a readability refactor, added comments, index).
3. Reload the warehouse and run `06_regression_baseline_snapshot.sql` again.
4. Diff the two outputs. **Any difference means the change altered the
   analytical dataset and must not be released**, since it would silently
   change the Power BI dashboard.

## Adding New Tests

Follow the existing pattern in any script: build a query whose result set
represents *violations*, count it into `@failures`, then `PRINT`/`RAISERROR`
based on that count. This keeps every test both human-readable during
development and machine-checkable in automation.