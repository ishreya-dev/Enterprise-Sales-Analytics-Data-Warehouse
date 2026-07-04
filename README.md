# SQL Data Warehouse & Analytics Engagement
### Enterprise Data Platform Modernization — Sales Analytics Domain

[![SQL Server](https://img.shields.io/badge/SQL%20Server-CC2927?style=for-the-badge&logo=microsoftsqlserver&logoColor=white)](#)
[![Power BI](https://img.shields.io/badge/Power%20BI-F2C811?style=for-the-badge&logo=powerbi&logoColor=black)](#)
[![Medallion Architecture](https://img.shields.io/badge/Architecture-Medallion-blue?style=for-the-badge)](#)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](LICENSE)
[![Status](https://img.shields.io/badge/Status-Production%20Ready-success?style=for-the-badge)](#)

---

## 1. Executive Summary

This repository documents the design, build, and hardening of a SQL Server–based data
warehouse that consolidates sales data from two source systems — a **CRM** platform and
an **ERP** platform — into a single, analytics-ready **Sales Data Mart**. The warehouse
follows the **Medallion Architecture** (Bronze → Silver → Gold) and feeds a live
**Power BI** semantic model and dashboard already in production use.

This engagement is scoped as a **modernization and hardening exercise**, not a
redesign. The analytical output — the Gold layer star schema — is a **stable,
contractually-frozen interface** consumed downstream by Power BI. All work in this
repository improves the *engineering* around that interface (documentation, code
quality, testing, observability, performance) while leaving the interface itself,
and therefore every number on the dashboard, unchanged.

## 2. Business Problem

Sales, customer, and product data originates in two disconnected source systems
(CRM and ERP) as flat-file exports. Prior to this warehouse, there was no single,
trusted, query-ready view of sales performance — analysts had to reconcile
customer and product identifiers across systems manually, and there was no
repeatable, auditable process for cleansing or validating the data before it
reached reporting tools.

## 3. Business Objectives

| # | Objective |
|---|-----------|
| 1 | Provide a single, trusted source of truth for sales, customer, and product data |
| 2 | Automate ingestion and cleansing of CRM and ERP extracts on a repeatable schedule |
| 3 | Resolve identity and structural conflicts between source systems (customer keys, product keys, category codes) |
| 4 | Expose a business-friendly, query-ready star schema for self-service analytics and BI |
| 5 | Establish data quality controls that can be run on demand and audited |
| 6 | Ensure the platform is maintainable, testable, and safe to extend without breaking existing reports |

## 4. Business Value

- **Faster decisions** — Customer behavior, product performance, and sales trend
  questions are answered with a single SQL query or Power BI report instead of
  manual spreadsheet reconciliation.
- **Trust in numbers** — A documented data quality framework (Section 10) means
  stakeholders know *what* has been validated and *how*.
- **Lower change risk** — Source-to-target mapping and a frozen Gold contract
  (Section 8) mean the team can enhance the pipeline without silently breaking
  the Power BI dashboard.
- **Analyst self-service** — A denormalized star schema means BI and ad-hoc SQL
  users don't need to understand source-system quirks to build a report.

## 5. Project Scope

**In scope**
- Bronze, Silver, and Gold layer SQL objects (tables, views, stored procedures)
- CRM and ERP CSV ingestion (customer, product, sales, location, category, birth-date data)
- Data cleansing, standardization, and business-rule transformations
- Star schema modeling (`gold.dim_customers`, `gold.dim_products`, `gold.fact_sales`)
- Data quality validation scripts
- Documentation, testing, and production-readiness artifacts (this repository)

**Out of scope**
- Historical tracking / Slowly Changing Dimensions (the warehouse reflects the
  latest snapshot only — see [Known Limitations](docs/low_level_design.md))
- Real-time / streaming ingestion (batch only)
- Any change to the Gold layer schema, business logic, or the Power BI semantic model

## 6. Architecture Overview

The platform follows a three-layer **Medallion Architecture**:

```
 Sources (CSV)        Bronze              Silver                Gold                Consume
┌──────────────┐   ┌───────────┐    ┌────────────────┐   ┌────────────────┐   ┌───────────────┐
│  CRM exports  │──▶│  Raw      │───▶│  Cleansed &     │──▶│  Business-      │──▶│  Power BI      │
│  ERP exports  │   │  as-is    │    │  standardized   │   │  ready views    │   │  Ad-hoc SQL    │
└──────────────┘   │  tables   │    │  tables         │   │  (star schema)  │   │  Analytics     │
                    └───────────┘    └────────────────┘   └────────────────┘   └───────────────┘
```

| Layer | Object Type | Load Pattern | Purpose |
|-------|-------------|--------------|---------|
| **Bronze** | Tables | Full load (truncate & bulk insert) | Raw traceability of source extracts, no transformation |
| **Silver** | Tables | Full load (truncate & insert via stored procedure) | Cleansing, standardization, normalization, enrichment |
| **Gold** | Views | None (computed on read) | Business-ready star schema for reporting and analytics |

See [`docs/high_level_design.md`](docs/high_level_design.md) for the full architectural
narrative and [`docs/architecture_decision_record.md`](docs/architecture_decision_record.md)
for why Medallion (over Inmon, Data Vault, or straight Kimball staging) was selected.

## 7. Technology Stack

| Component | Technology |
|-----------|------------|
| Database engine | Microsoft SQL Server |
| Ingestion | `BULK INSERT` from CSV |
| Transformation | T-SQL stored procedures (`bronze.load_bronze`, `silver.load_silver`) |
| Semantic / analytical layer | T-SQL views (`gold.dim_customers`, `gold.dim_products`, `gold.fact_sales`) |
| BI / consumption | Power BI (Import/DirectQuery against Gold views) |
| Version control | Git / GitHub |
| Diagramming | draw.io |

## 8. Data Sources

| Source System | Entities | Format | Delivery |
|---|---|---|---|
| **CRM** | Customer master, product master, sales transactions | CSV | File drop, batch |
| **ERP** | Customer demographics (birthdate, gender), customer location, product category hierarchy | CSV | File drop, batch |

Full column-level lineage is documented in
[`docs/source_to_target_mapping.md`](docs/source_to_target_mapping.md).

## 9. Data Warehouse Layers

- **Bronze** — 6 tables mirroring source structure exactly (`crm_cust_info`,
  `crm_prd_info`, `crm_sales_details`, `erp_cust_az12`, `erp_loc_a101`, `erp_px_cat_g1v2`).
  No business logic, no filtering — this is the auditable "as received" record.
- **Silver** — Same 6 entities, now cleansed: trimmed strings, standardized codes
  (e.g., `M`/`F` → `Male`/`Female`), deduplicated on business key, derived columns
  (e.g., product end-date inferred from the next record's start date), and invalid
  value handling (e.g., future birthdates nulled, non-positive prices/sales recalculated).
- **Gold** — 3 business-ready objects modeled as a star schema (Section 12).

## 10. Data Flow

```
CRM.cust_info ──┐
CRM.prd_info ───┼─▶ bronze.crm_* ─▶ silver.crm_* ──┐
CRM.sales_details┘                                   ├─▶ gold.fact_sales
ERP.cust_az12 ──┐                                    │
ERP.loc_a101 ───┼─▶ bronze.erp_* ─▶ silver.erp_* ──┼─▶ gold.dim_customers
ERP.px_cat_g1v2 ┘                                    └─▶ gold.dim_products
```

Full lineage diagram: [`docs/entity_relationship_diagram.md`](docs/entity_relationship_diagram.md).

## 11. ETL Strategy

| Aspect | Approach |
|---|---|
| Extraction | Pull, full extraction from CSV files per batch |
| Load pattern | Full load — truncate & insert/bulk insert (no incremental/CDC in current scope) |
| Processing | Batch, on demand via stored procedure execution |
| Deduplication | `ROW_NUMBER()` window function on business key, keeping the most recent record |
| Error handling | `TRY...CATCH` blocks in both load procedures, with error message/number/state surfaced |
| Logging | Step-level `PRINT` timing statements per table load (start/end/duration) |

Proposed enhancements (not yet implemented — see Section 20) include structured
ETL audit logging to a table instead of `PRINT` output, and incremental load
design for future scale. See [`docs/etl_design.md`](docs/etl_design.md).

## 12. Data Quality Framework

Two quality-check scripts validate the pipeline at each boundary:

- **`quality_checks_silver.sql`** — primary key null/duplicate checks, unwanted
  whitespace checks, standardization/consistency checks on categorical fields,
  invalid date range checks, and sales/quantity/price arithmetic consistency checks.
- **`quality_checks_gold.sql`** — surrogate key uniqueness in both dimensions,
  and referential integrity between `fact_sales` and its two dimensions.

These map to the ten data quality dimensions detailed in
[`docs/data_quality_framework.md`](docs/data_quality_framework.md) (duplicate
detection, null handling, invalid values, missing keys, referential integrity,
business rule validation, data type validation, outlier detection, completeness,
consistency).

## 13. Data Modeling Strategy

The Gold layer uses a **Kimball-style star schema**: one fact table surrounded
by conformed dimensions, optimized for read performance and BI tool
compatibility. Surrogate keys are generated deterministically via `ROW_NUMBER()`
over the natural key, so the model remains stable across reloads within a batch.

**⚠️ This schema is frozen.** No table, column, relationship, or business rule
in the Gold layer may change without a corresponding Power BI model update — see
Section 21 (Power BI Integration) and the
[Architecture Decision Record](docs/architecture_decision_record.md).

## 14. Fact & Dimension Tables

| Table | Type | Grain | Row Identifier |
|---|---|---|---|
| `gold.dim_customers` | Dimension | One row per customer | `customer_key` (surrogate) |
| `gold.dim_products` | Dimension | One row per current product | `product_key` (surrogate) |
| `gold.fact_sales` | Fact | One row per sales order line | `order_number` + `product_key` + `customer_key` |

Full column-level definitions: [`docs/data_dictionary.md`](docs/data_dictionary.md).
Relationship diagram: [`docs/entity_relationship_diagram.md`](docs/entity_relationship_diagram.md).

## 15. Business KPIs

The Gold layer supports (non-exhaustively):

- Total sales, quantity, and average price — overall and by any dimension attribute
- Customer segmentation by country, gender, marital status, and age/birthdate
- Product performance by category, subcategory, product line, and maintenance flag
- Sales trends over time (order date, shipping date, due date)
- Order fulfillment timing (order-to-ship, order-to-due variance)

## 16. Analytics Layer

Because the Gold layer is exposed as views, analysts can query it directly with
standard SQL (joins, window functions, aggregations) without needing to
understand Bronze/Silver cleansing logic — that complexity is fully encapsulated
upstream.

## 17. Power BI Integration

- **Connection**: Power BI connects directly to the three `gold` schema views.
- **Semantic layer**: Relationships mirror the physical foreign keys
  (`fact_sales.customer_key → dim_customers.customer_key`,
  `fact_sales.product_key → dim_products.product_key`), both one-to-many.
- **Refresh**: Scheduled/manual refresh triggers `EXEC bronze.load_bronze;`
  followed by `EXEC silver.load_silver;`, then a Power BI dataset refresh against
  the Gold views (Gold has no load step — it computes on read).
- **Change control**: Because Power BI measures, calculated columns, and
  relationships are built against today's Gold column names and types, **any**
  change to the Gold layer must be treated as a breaking change and reviewed
  against the dashboard before release.

Details: [`docs/power_bi_integration.md`](docs/power_bi_integration.md) *(planned — Phase 2)*.

## 18. Testing Strategy

Current: `quality_checks_silver.sql` and `quality_checks_gold.sql` provide
manual, ad-hoc validation.

Planned (Phase 2 — see [`docs/testing_strategy.md`](docs/testing_strategy.md)):
a `tests/` suite covering row-count validation, duplicate validation, null
validation, referential integrity, schema validation, business-rule validation,
and regression tests that snapshot Gold layer output to detect any unintended
change to the analytical dataset.

## 19. Performance Optimization

Planned recommendations (documented, not yet applied — all are additive and
carry no risk to Power BI output):

- Non-clustered indexes on Silver join/filter columns (`cst_key`, `cid`, `sls_prd_key`, `sls_cust_id`)
- Updated statistics after each load
- Execution plan review of the three Gold views under BI query patterns
- Incremental load design as a future alternative to full truncate-and-reload

Details: [`docs/performance_optimization_guide.md`](docs/performance_optimization_guide.md) *(planned — Phase 2)*.

## 20. Security Considerations

- Least-privilege service accounts for the ETL process (read on source file
  share, write on `bronze`/`silver` schemas only)
- No credentials or connection strings committed to source control
- Gold layer views can be the sole grant surface for BI/analyst roles, keeping
  Bronze/Silver access restricted to the data engineering team

## 21. Scalability

The current full-load pattern is appropriate for the present data volume.
As volume grows, the documented incremental-load and partitioning strategy
(Section 19) provides a path forward without altering the Gold contract.

## 22. Repository Structure

```
data-warehouse-project/
│
├── datasets/                     # Raw CRM and ERP CSV extracts
│
├── docs/                         # Engagement documentation (this phase + planned)
│   ├── business_requirements_document.md
│   ├── data_dictionary.md
│   ├── source_to_target_mapping.md
│   ├── entity_relationship_diagram.md
│   ├── data_architecture.png / .drawio
│   ├── data_flow.png
│   ├── data_integration.png
│   ├── data_model.png
│   └── naming_conventions.md
│
├── scripts/
│   ├── bronze/                   # ddl_bronze.sql, proc_load_bronze.sql
│   ├── silver/                   # ddl_silver.sql, proc_load_silver.sql, quality_checks_silver.sql
│   └── gold/                     # ddl_gold.sql, quality_checks_gold.sql
│
├── tests/                        # Planned — Phase 2 automated validation suite
│
├── init_database.sql
├── README.md
├── LICENSE
└── .gitignore
```

## 23. Deployment Steps

1. Run `init_database.sql` to create the `DataWarehouse` database and the
   `bronze` / `silver` / `gold` schemas.
2. Run `scripts/bronze/ddl_bronze.sql` to create Bronze tables.
3. Run `scripts/silver/ddl_silver.sql` to create Silver tables.
4. Run `scripts/gold/ddl_gold.sql` to create Gold views.
5. Update the file paths inside `proc_load_bronze.sql` to point at your local
   `datasets/` directory.
6. Execute `EXEC bronze.load_bronze;`
7. Execute `EXEC silver.load_silver;`
8. Run `quality_checks_silver.sql` and `quality_checks_gold.sql` and confirm no
   unexpected result sets.
9. Point Power BI (or any BI tool) at the three `gold` views.

## 24. Future Improvements

- Structured ETL audit/logging tables (batch id, row counts, duration, status) in place of `PRINT`
- Automated `tests/` suite (Phase 2)
- Incremental loading for `crm_sales_details`
- SCD Type 2 historization for `dim_customers` if business need emerges
- CI pipeline to run quality checks and regression tests on every commit

## 25. Lessons Learned

- Separating "as-is" (Bronze) from "cleansed" (Silver) from "business-ready"
  (Gold) makes it far easier to reason about *where* a data quality issue was
  introduced versus where it was resolved.
- Freezing the Gold contract early, and documenting it explicitly, is what
  makes it safe to continue improving the pipeline underneath a live BI tool.

## 26. Skills Demonstrated

SQL Development · Data Engineering · Data Warehousing (Medallion Architecture) ·
ETL Design · Dimensional/Star-Schema Data Modeling · Data Quality Engineering ·
BI Integration (Power BI) · Technical & Business Documentation · Test Strategy Design

---

## License

This project is licensed under the [MIT License](LICENSE).
