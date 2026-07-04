# Data Validation Rules
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering |
| **Status** | Approved — catalogs rules as implemented |
| **Related Documents** | [Data Quality Framework](data_quality_framework.md) (dimension-level view), `scripts/silver/quality_checks_silver.sql`, `scripts/gold/quality_checks_gold.sql`, `tests/` |

---

## 1. Purpose and Scope

The [Data Quality Framework](data_quality_framework.md) organizes quality
controls by *dimension* (duplicate detection, null handling, etc.). This
document is the complementary **rule-by-rule registry** — each individual
validation rule gets a stable ID, precise logic, severity, and a pointer to
exactly where it's implemented, so a specific rule can be referenced,
audited, or extended without ambiguity.

## 2. Rule ID Convention

`DVR-<layer>-<sequence>` — e.g., `DVR-SLV-001` is the first rule scoped to
the Silver layer, `DVR-GLD-001` is the first rule scoped to Gold.

## 3. Silver Layer Rules

| Rule ID | Rule | Logic | Severity | Implemented In |
|---|---|---|---|---|
| DVR-SLV-001 | Customer ID is non-null and unique | `cst_id IS NOT NULL` and no duplicates after dedup | Critical | `quality_checks_silver.sql`, `tests/null_and_duplicate_validation.sql` |
| DVR-SLV-002 | Customer key has no unwanted whitespace | `cst_key = TRIM(cst_key)` | Minor | `quality_checks_silver.sql` |
| DVR-SLV-003 | Marital status is a standardized value | `cst_marital_status IN ('Single', 'Married', 'n/a')` | Medium | `tests/business_rule_validation.sql` |
| DVR-SLV-004 | Gender is a standardized value | `cst_gndr IN ('Male', 'Female', 'n/a')` | Medium | `tests/business_rule_validation.sql` |
| DVR-SLV-005 | Product ID is non-null and unique | `prd_id IS NOT NULL` and no duplicates | Critical | `quality_checks_silver.sql`, `tests/null_and_duplicate_validation.sql` |
| DVR-SLV-006 | Product name has no unwanted whitespace | `prd_nm = TRIM(prd_nm)` | Minor | `quality_checks_silver.sql` |
| DVR-SLV-007 | Product cost is non-null and non-negative | `prd_cost >= 0` (nulls defaulted to 0 upstream) | Medium | `quality_checks_silver.sql` |
| DVR-SLV-008 | Product line is a standardized value | `prd_line IN ('Mountain', 'Road', 'Other Sales', 'Touring', 'n/a')` | Medium | `tests/business_rule_validation.sql` |
| DVR-SLV-009 | Product start date does not follow end date | `prd_start_dt <= prd_end_dt` (or `prd_end_dt IS NULL`) | Critical | `quality_checks_silver.sql`, `tests/business_rule_validation.sql` |
| DVR-SLV-010 | Sales order date does not follow ship/due dates | `sls_order_dt <= sls_ship_dt AND sls_order_dt <= sls_due_dt` | Critical | `quality_checks_silver.sql`, `tests/business_rule_validation.sql` |
| DVR-SLV-011 | Sales amount equals quantity × price, all positive | `sls_sales = sls_quantity * sls_price AND all > 0` | Critical | `quality_checks_silver.sql`, `tests/business_rule_validation.sql` |
| DVR-SLV-012 | Birthdate is within plausible range | `bdate BETWEEN '1924-01-01' AND GETDATE()` | Medium | `quality_checks_silver.sql`, `tests/business_rule_validation.sql` |
| DVR-SLV-013 | Country values are standardized | Distinct-value review against known standardized set | Low | `quality_checks_silver.sql` (manual review pattern) |

## 4. Gold Layer Rules

| Rule ID | Rule | Logic | Severity | Implemented In |
|---|---|---|---|---|
| DVR-GLD-001 | Customer surrogate key is unique | No duplicate `customer_key` in `gold.dim_customers` | Critical | `quality_checks_gold.sql`, `tests/null_and_duplicate_validation.sql` |
| DVR-GLD-002 | Product surrogate key is unique | No duplicate `product_key` in `gold.dim_products` | Critical | `quality_checks_gold.sql`, `tests/null_and_duplicate_validation.sql` |
| DVR-GLD-003 | Every fact row resolves to a valid customer | No `fact_sales.customer_key` without a matching `dim_customers.customer_key` (where not null) | Critical | `quality_checks_gold.sql`, `tests/referential_integrity_validation.sql` |
| DVR-GLD-004 | Every fact row resolves to a valid product | No `fact_sales.product_key` without a matching `dim_products.product_key` (where not null) | Critical | `quality_checks_gold.sql`, `tests/referential_integrity_validation.sql` |
| DVR-GLD-005 | Gold schema matches documented contract | All Data Dictionary columns present with correct names on all three Gold objects | Critical | `tests/schema_validation.sql` |
| DVR-GLD-006 | `fact_sales` row count matches Silver 1:1 | `COUNT(gold.fact_sales) = COUNT(silver.crm_sales_details)` | Critical | `tests/row_count_validation.sql` |
| DVR-GLD-007 | Gold output is unchanged after a pipeline modification | Row counts + checksums identical before/after a change | Critical (release-gating) | `tests/regression_baseline_snapshot.sql` |

## 5. Proposed Rules (not yet implemented — see Data Quality Framework Gap Analysis)

| Proposed Rule ID | Rule | Rationale | Status |
|---|---|---|---|
| DVR-SLV-014 (proposed) | Sales amount / price outlier scan (N standard deviations from category mean) | Outlier Detection dimension currently uncovered | Requires business input on thresholds before implementation — see [Data Quality Framework §4](data_quality_framework.md#4-gap-analysis) |
| DVR-SLV-015 (proposed) | Implausible customer age flag (birthdate implying age > 100) | Passes existing range check but worth surfacing | Proposed as informational-only, non-blocking |

## 6. Severity Definitions

| Severity | Meaning |
|---|---|
| **Critical** | Violation indicates broken keys, broken joins, or a materially wrong analytical number — must block progression to Gold/Power BI refresh |
| **Medium** | Violation indicates a data quality defect that affects trust/readability but does not break joins or aggregate totals |
| **Minor** | Cosmetic/formatting issue (e.g., whitespace) unlikely to affect analysis but worth cleaning |
| **Low** | Informational — worth periodic manual review, not worth automated blocking |

## 7. Rule Ownership

All rules in Sections 3–4 are currently owned by Data Engineering and
executed via the scripts referenced. Proposed rules in Section 5 require
sign-off from a business stakeholder on thresholds before promotion to an
implemented, numbered rule.