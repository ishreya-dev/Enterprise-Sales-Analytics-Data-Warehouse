# Business Requirements Document (BRD)
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering / Analytics Engineering |
| **Status** | Approved — Baseline (Gold layer frozen) |
| **Related Documents** | [High Level Design](high_level_design.md), [Data Dictionary](data_dictionary.md), [Source-to-Target Mapping](source_to_target_mapping.md) |

---

## 1. Business Context

The organization sells products through processes tracked in two disconnected
systems: a CRM (customer and order-facing) and an ERP (product and location
reference data). Each system exports its data as CSV files. There is currently
no unified, trustworthy dataset that lets analysts or leadership answer basic
questions about sales performance, customer behavior, or product performance
without manually reconciling records across the two systems.

## 2. Business Problem Statement

> "We cannot reliably answer 'how are we performing with which customers, on
> which products, over time' without manual, error-prone reconciliation of two
> disconnected source systems."

## 3. Stakeholders

| Stakeholder | Interest |
|---|---|
| Business / Sales Leadership | Trusted KPIs on customer and product performance |
| BI / Reporting Analysts | Query-ready model for Power BI dashboards and ad-hoc analysis |
| Data Engineering | Maintainable, testable pipeline that can evolve safely |
| Data Governance | Data quality assurance and documented lineage |

## 4. Business Objectives

1. Consolidate CRM and ERP data into one queryable data model.
2. Resolve customer and product identity conflicts between the two systems.
3. Cleanse and standardize inconsistent source values (codes, casing, whitespace, invalid dates/prices).
4. Provide a stable, documented analytical schema for BI consumption.
5. Establish repeatable data quality validation.

## 5. Functional Requirements

| ID | Requirement |
|---|---|
| FR-01 | The system shall ingest CRM customer, product, and sales CSV extracts |
| FR-02 | The system shall ingest ERP customer demographic, location, and product category CSV extracts |
| FR-03 | The system shall deduplicate customer records, retaining the most recently created record per customer |
| FR-04 | The system shall standardize categorical codes (marital status, gender, country, product line) into readable business values |
| FR-05 | The system shall derive product validity end-dates from the next product revision's start date |
| FR-06 | The system shall recalculate sales amount where the source value is missing or inconsistent with quantity × price |
| FR-07 | The system shall expose a star schema (one fact table, two dimensions) for reporting |
| FR-08 | The system shall support Power BI as a downstream BI consumer without requiring changes to Power BI's data model |

## 6. Non-Functional Requirements

| ID | Requirement |
|---|---|
| NFR-01 | Full pipeline (Bronze → Silver) shall complete within a single scheduled batch window |
| NFR-02 | Data quality checks shall be runnable independently of the load procedures |
| NFR-03 | All load procedures shall capture and surface errors without silently failing |
| NFR-04 | The Gold layer schema shall remain backward compatible with the existing Power BI semantic model |
| NFR-05 | All ETL logic shall be documented at the column/transformation level (source-to-target mapping) |

## 7. Assumptions

- Source CSV files follow the CRM/ERP formats currently observed (headers, delimiters, encodings) and are placed in a stable location prior to each batch load.
- Historical tracking of dimension changes (SCD) is not currently a business requirement — only the latest state per entity is needed.
- Power BI is the primary and only current BI consumer of the Gold layer.

## 8. Constraints

- **The Gold layer schema, column names, and business logic are frozen** and must not change, because a production Power BI dashboard is already built against them.
- SQL Server is the fixed target platform for this phase.
- No real-time/streaming ingestion is in scope.

## 9. Risks & Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| A well-intentioned SQL "improvement" silently changes Gold output | Breaks live Power BI dashboard | Gold layer is documented as frozen; regression tests (Phase 2) will snapshot and diff Gold output before/after any change |
| Source file schema drift (new/renamed columns) | Load failure or silent data loss | Schema validation tests (Phase 2); `TRY...CATCH` error surfacing in load procedures |
| Duplicate or null business keys in source | Broken joins, inflated fact rows | Documented dedup logic (`ROW_NUMBER()`) and null/duplicate quality checks already in place |
| Full-load pattern doesn't scale as volume grows | Longer batch windows | Incremental load design documented as a future improvement |

## 10. Acceptance Criteria

- [ ] All CRM and ERP entities load successfully into Bronze without transformation.
- [ ] Silver layer passes all checks in `quality_checks_silver.sql` with no unexpected result rows.
- [ ] Gold layer passes all checks in `quality_checks_gold.sql` (unique surrogate keys, full referential integrity between fact and dimensions).
- [ ] Power BI dashboard renders identical figures before and after any documentation/engineering enhancement introduced by this engagement.

## 11. Deliverables

- Bronze / Silver / Gold SQL objects (existing, unchanged)
- This documentation set (BRD, Data Dictionary, Source-to-Target Mapping, ERD, and planned Phase 2/3 artifacts)
- Data quality validation scripts
- (Planned) Automated test suite, ETL audit logging design, performance guide

## 12. Client Handover Notes

- The Gold layer is the **contract** with Power BI. Any future requirement that
  appears to need a Gold schema change should be raised as a new, versioned
  requirement with BI model impact assessment — not implemented as a silent
  modification to the existing views.
- Re-running `EXEC bronze.load_bronze;` then `EXEC silver.load_silver;` fully
  refreshes the warehouse from the latest source files; the Gold views require
  no separate load step.