# Architecture Decision Record (ADR)
### Sales Data Warehouse & Analytics Platform

| | |
|---|---|
| **Document Owner** | Data Engineering / Analytics Engineering |
| **Status** | Accepted — decisions below are implemented and in production |
| **Related Documents** | [High Level Design](high_level_design.md), [Low Level Design](low_level_design.md) |

Each decision follows the same format: Context, Decision, Alternatives
Considered, Consequences. All decisions below are already implemented;
this document records *why*, for future maintainers and reviewers.

---

## ADR-001: Medallion Architecture (Bronze/Silver/Gold) over Inmon, Kimball-staging, or Data Vault

**Context:** The warehouse needed a repeatable pattern for moving data from
two disconnected source systems (CRM, ERP) to a BI-ready model, with a clear
place to put raw data, cleansing logic, and business logic respectively.

**Decision:** Adopt the **Medallion Architecture** — three layers (Bronze,
Silver, Gold) within one database, using schemas rather than separate
databases.

**Alternatives Considered:**

| Approach | Pattern | Why not chosen |
|---|---|---|
| **Inmon** | Source → Stage → 3NF Enterprise Data Warehouse → Data Marts | Requires a normalized (3NF) enterprise model as an intermediate step — significantly more upfront modeling effort than this engagement's two-source, single-domain (sales) scope justifies |
| **Kimball (bus architecture)** | Source → Stage → Data Marts directly | Skips an explicit "cleansed but not yet business-modeled" layer; conflates data cleansing with dimensional modeling in one step, making it harder to isolate where a data quality issue was introduced |
| **Data Vault** | Source → Stage → Raw Vault → Business Vault → Data Marts | Optimized for auditability and highly agile/parallel loading at enterprise scale with many source systems; the hub/satellite/link modeling overhead is unwarranted for two source systems and one business domain |
| **Medallion (chosen)** | Source → Bronze (raw) → Silver (cleansed) → Gold (business-ready, star schema) | Provides the same conceptual separation of concerns as Data Vault (raw vs. cleansed vs. business) with dramatically less modeling overhead, and produces a Kimball-style star schema at the end — the format BI tools expect natively |

**Consequences:**
- ✅ Clear separation of concerns: traceability (Bronze), correctness (Silver), business meaning (Gold)
- ✅ Each layer independently testable (see `tests/` suite — one file per layer boundary)
- ✅ Familiar to BI tools and analysts (Gold is a standard star schema)
- ⚠️ No built-in historization — Medallion as implemented here does not itself provide SCD tracking; that would be a separate, additive decision (see ADR-004)

---

## ADR-002: Star Schema (not Snowflake) for the Gold Layer

**Context:** `gold.dim_products` embeds `category`, `subcategory`, and
`maintenance` directly rather than normalizing them into a separate
category dimension table.

**Decision:** Use a **fully denormalized star schema** — one fact table
(`fact_sales`) with two flat dimensions (`dim_customers`, `dim_products`).

**Alternatives Considered:**

| Approach | Trade-off |
|---|---|
| **Snowflake schema** (normalize `dim_products` into `dim_products` + `dim_category` + `dim_subcategory`) | Reduces storage redundancy and centralizes category updates, but requires BI tools to traverse additional joins for every product-category question, and adds relationship complexity to the Power BI model |
| **Star schema (chosen)** | Slight data redundancy (category/subcategory values repeated per product row) in exchange for query simplicity — a single join from fact to each dimension answers most business questions |

**Consequences:**
- ✅ Power BI relationships stay simple (2 relationships total: fact→customers, fact→products)
- ✅ Faster ad-hoc SQL for analysts — no need to know the category hierarchy lives in a separate table
- ⚠️ If category/subcategory naming changes at the source, it's re-derived on every Gold view execution rather than updated once in a shared table — acceptable given Gold has no separate load step and always reflects current Silver state

---

## ADR-003: Gold Layer Implemented as Views, Not Materialized Tables

**Context:** Bronze and Silver are physical tables populated by stored
procedures; Gold could have been implemented the same way (a `gold.load_gold`
procedure populating physical Gold tables) or as views computed on read.

**Decision:** Implement Gold as **views** with no separate load step.

**Alternatives Considered:**

| Approach | Trade-off |
|---|---|
| **Materialized Gold tables** (via a `gold.load_gold` procedure) | Would allow indexing directly on Gold objects and avoid recomputing joins per query, at the cost of an additional load step to keep in sync with Silver, and additional storage |
| **Views (chosen)** | Always reflects the current Silver state with zero additional load step or sync risk; trades some per-query computation cost for simplicity and zero staleness |

**Consequences:**
- ✅ Impossible for Gold to be "out of sync" with Silver — it's computed live
- ✅ One fewer procedure to maintain, test, and schedule
- ⚠️ Every Power BI query against Gold re-executes the underlying joins — acceptable at current data volume; if this becomes a bottleneck, converting to indexed views or materialized tables is a documented future option (see [Performance Optimization Guide](performance_optimization_guide.md)) that would require careful validation against the regression snapshot to ensure no output change

---

## ADR-004: No Slowly Changing Dimension (SCD) Historization

**Context:** `gold.dim_customers` and `gold.dim_products` always reflect the
latest known state of each entity; there is no mechanism to see what a
customer's country or a product's cost was as of a past date.

**Decision:** Do not implement SCD Type 1, 2, or otherwise. Every reload
simply reflects current Silver state.

**Alternatives Considered:**

| Approach | Trade-off |
|---|---|
| **SCD Type 1** (overwrite, no history) | This is effectively what happens today via full truncate/reload — no explicit SCD logic was needed to achieve it |
| **SCD Type 2** (versioned rows with valid-from/valid-to) | Would let Power BI answer "what did this look like as of last quarter," but requires adding effective-dating columns to Gold, a new key structure, and a Power BI model change to handle multiple versions per business entity |
| **No historization (chosen)** | Matches the explicit BRD requirement ("only the latest state per entity is needed") and avoids any Gold schema change |

**Consequences:**
- ✅ Simplest possible model; matches documented business requirement
- 🚫 If a future business need requires historical trend analysis by
  customer/product attribute, that would require a **Gold schema change**
  and **must not be implemented without a full Power BI model review** — this
  is explicitly listed as a DO-NOT-IMPLEMENT-without-review item in the
  [Implementation Roadmap](implementation_roadmap.md)

---

## ADR-005: Full Load (Truncate & Reload) over Incremental Load

**Context:** Both Bronze and Silver truncate their target tables and reload
in full on every batch run, rather than inserting/updating only changed rows.

**Decision:** Full load for both layers, for the current data volume.

**Alternatives Considered:**

| Approach | Trade-off |
|---|---|
| **Incremental load (CDC, watermarking, or merge-based upsert)** | Would reduce load time and I/O as data volume grows, but requires source systems to expose a reliable change-indicator (timestamp, CDC feed) and adds significant procedural complexity (merge logic, late-arriving data handling) |
| **Full load (chosen)** | Simple, fully idempotent (see HLD §5), and appropriate for the current data volume and batch window |

**Consequences:**
- ✅ Simplicity — no merge/upsert logic to maintain or debug
- ✅ Guaranteed consistency — every reload starts from a clean slate
- ⚠️ Load time scales linearly with source volume; documented as a future
  scalability lever (see [Performance Optimization Guide](performance_optimization_guide.md)) rather than a current problem

---

## ADR-006: SQL Server as the Target Platform

**Context:** The warehouse could target any relational engine; SQL Server
was selected.

**Decision:** Microsoft SQL Server, using native `BULK INSERT`, T-SQL stored
procedures, and T-SQL views.

**Alternatives Considered:** Not formally evaluated as part of this
engagement — SQL Server was a given constraint from the outset (existing
Power BI dashboard and organizational SQL Server licensing/skillset).

**Consequences:**
- ✅ Native `BULK INSERT` performance for CSV ingestion
- ✅ Direct, well-supported Power BI connector
- ⚠️ Ties the pipeline to SQL Server-specific syntax (e.g., `TRY...CATCH`,
  `ROW_NUMBER()`/`LEAD()` window functions) — acceptable given no
  multi-platform requirement exists

---

## Summary Table

| ADR | Decision | Reversible without Gold impact? |
|---|---|---|
| ADR-001 | Medallion Architecture | No — foundational to the whole pipeline |
| ADR-002 | Star schema (not snowflake) | No — would require Gold DDL/view changes and a Power BI model rebuild |
| ADR-003 | Gold as views (not materialized tables) | Yes, if implemented as indexed views/materialized tables with identical output — must be regression-tested |
| ADR-004 | No SCD historization | No — adding SCD later is a Gold schema change requiring BI review |
| ADR-005 | Full load (not incremental) | Yes, if incremental load is proven to produce identical Gold output — must be regression-tested |
| ADR-006 | SQL Server platform | No — foundational |