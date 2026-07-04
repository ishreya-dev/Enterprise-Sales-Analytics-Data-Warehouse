# Power BI Integration
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering / BI |
| **Status** | Describes the guaranteed structure of the Gold contract; report-specific details flagged for confirmation |
| **Related Documents** | [Data Dictionary](data_dictionary.md), [Entity Relationship Diagram](entity_relationship_diagram.md), [Architecture Decision Record](architecture_decision_record.md) |

> **A note on scope:** This document describes what is structurally
> guaranteed by the Gold layer (schema, relationships, refresh
> dependencies) with confidence, since that is defined in
> `scripts/gold/ddl_gold.sql`. Anything specific to the live Power BI file
> itself — exact measure DAX, report page names, visual choices — is **not**
> independently verifiable from this repository and is marked below as
> **"Confirm against the live `.pbix` file"** rather than assumed.

---

## 1. Dataset Architecture

Power BI connects to exactly three source objects, all in the `gold` schema:

| Gold Object | Power BI Table Role |
|---|---|
| `gold.dim_customers` | Dimension |
| `gold.dim_products` | Dimension |
| `gold.fact_sales` | Fact |

No other Bronze or Silver object should be exposed to Power BI — Gold is the
intended and only sanctioned consumption surface (see README §17, ADR-001).

**Connection mode:** Not verifiable from this repository (Import vs.
DirectQuery vs. Composite). *Confirm against the live `.pbix` file* — this
materially affects refresh behavior and is referenced in Section 3.

## 2. Star Schema Relationships

| From | To | Cardinality | Cross-filter direction (Power BI default assumption) |
|---|---|---|---|
| `gold.fact_sales.customer_key` | `gold.dim_customers.customer_key` | Many-to-one | Single (dimension filters fact) |
| `gold.fact_sales.product_key` | `gold.dim_products.product_key` | Many-to-one | Single (dimension filters fact) |

These relationships mirror the physical join logic already present in
`gold.fact_sales`'s definition — Power BI's model relationships should be a
direct reflection of this, not a redefinition. *Confirm the live model's
relationship cardinality/cross-filter settings match this table.*

Full column-level detail: [Data Dictionary](data_dictionary.md).
Diagram: [Entity Relationship Diagram](entity_relationship_diagram.md).

## 3. Refresh Strategy

**Warehouse-side (guaranteed by this repository):**

```
EXEC bronze.load_bronze;   -- must complete first
EXEC silver.load_silver;   -- must complete second
-- Gold views require no separate load step; they reflect Silver immediately
```

**Power BI-side refresh sequencing:** A Power BI dataset refresh should only
be triggered **after** `silver.load_silver` completes successfully. Since
neither procedure currently signals completion in a machine-readable way
(see [Error Handling & Logging Strategy §2](error_handling_and_logging_strategy.md)),
today this sequencing relies on either:
- A fixed time gap between the SQL batch schedule and the Power BI refresh schedule, or
- Manual coordination

**Recommendation:** Adopting the proposed `audit.etl_batch_log` table
(see Error Handling & Logging Strategy §4) would let a scheduler poll for
`status = 'SUCCESS'` before triggering the Power BI refresh — this is a
natural pairing between that proposal and this integration point, though
implementing the trigger logic itself is outside this repository's scope.

**Refresh frequency, gateway configuration, and dataset refresh history**:
*Confirm against the Power BI Service / live `.pbix` file* — not visible
from the SQL repository.

## 4. Semantic Layer

The "semantic layer" in Power BI terms — measures, calculated columns,
hierarchies, display folders — lives entirely inside the `.pbix`/dataset,
not in the SQL repository. What *is* guaranteed from the SQL side:

- All base columns available for measures are exactly those listed in the
  [Data Dictionary](data_dictionary.md) — no more, no less.
- `sales_amount`, `quantity`, and `price` on `fact_sales` are the natural
  base columns for core measures (Total Sales, Total Quantity, Average
  Price); the SQL guarantees `sales_amount = quantity × price` holds for
  every row post-cleansing (see [Data Validation Rules, DVR-SLV-011](data_validation_rules.md)).
- Any DAX measure definitions, calculation groups, or KPI targets currently
  in the dataset: *Confirm against the live `.pbix` file.*

## 5. Report Layer

Report pages, visuals, filters/slicers, and bookmarks are entirely
Power-BI-side artifacts. *Confirm against the live `.pbix` file* for an
inventory of existing pages and visuals. Suggested categories, based on the
Gold schema's evident intent (README §15, Business KPIs), that a report
layer would typically cover:

- Sales overview / trends over time
- Customer segmentation (country, gender, marital status)
- Product performance (category, subcategory, product line)

This is a suggestion for what the schema *supports*, not a confirmed
inventory of what currently exists in the report.

## 6. Best Practices (recommended, for future report/model changes)

1. **Never point a new visual or measure at anything outside the three Gold
   objects.** Bronze/Silver are not a sanctioned BI source.
2. **Any new measure should be validated against a known-good total** (e.g.,
   cross-check `SUM(sales_amount)` in Power BI against the same aggregate
   run directly in SQL against `gold.fact_sales`) before publishing.
3. **Before any Gold schema change is even proposed**, check this document,
   the Data Dictionary, and the ADR — a Gold change requires an explicit,
   reviewed Power BI model update, not a silent adjustment.
4. **Use `tests/regression_baseline_snapshot.sql`'s aggregate totals**
   (total sales amount, total quantity, distinct customer/product counts)
   as an independent cross-check against what the Power BI dataset reports
   after any refresh, especially after any SQL-side change.

## 7. What This Document Does Not Cover

- The actual current contents of the `.pbix` file (measures, pages, visuals) — requires direct inspection of the file, not available from this repository
- Row-level security, if any is configured in the dataset — *confirm against the live file*
- Gateway/refresh schedule configuration in the Power BI Service