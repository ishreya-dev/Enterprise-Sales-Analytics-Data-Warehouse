# Entity Relationship Diagram — Gold Layer (Sales Data Mart)

> Visual source files: `data_model.png` / `.drawio` in the repository root docs
> assets. The Mermaid diagram below is a text-native rendering of the same
> model for in-repo viewing and version-control diffing.

## Star Schema

```mermaid
erDiagram
    DIM_CUSTOMERS ||--o{ FACT_SALES : "customer_key"
    DIM_PRODUCTS  ||--o{ FACT_SALES : "product_key"

    DIM_CUSTOMERS {
        int customer_key PK
        int customer_id
        string customer_number
        string first_name
        string last_name
        string country
        string marital_status
        string gender
        date birthdate
        date create_date
    }

    DIM_PRODUCTS {
        int product_key PK
        int product_id
        string product_number
        string product_name
        string category_id
        string category
        string subcategory
        string maintenance
        int cost
        string product_line
        date start_date
    }

    FACT_SALES {
        string order_number
        int product_key FK
        int customer_key FK
        date order_date
        date shipping_date
        date due_date
        int sales_amount
        int quantity
        int price
    }
```

## Relationship Detail

| Relationship | Cardinality | Join Key | Enforcement |
|---|---|---|---|
| `dim_customers` → `fact_sales` | One-to-many (one customer, many order lines) | `customer_key` | Enforced logically in the Gold view's `LEFT JOIN`; validated by `quality_checks_gold.sql` |
| `dim_products` → `fact_sales` | One-to-many (one product, many order lines) | `product_key` | Enforced logically in the Gold view's `LEFT JOIN`; validated by `quality_checks_gold.sql` |

**Note on cardinality:** `fact_sales` is built with `LEFT JOIN`s from
`silver.crm_sales_details`, so a sales row with no matching customer or product
key would appear with a `NULL` `customer_key`/`product_key` rather than being
dropped. `quality_checks_gold.sql` specifically tests for and flags any such
orphaned fact rows — this is the referential integrity check already in place.

## Design Rationale

A **star schema** (rather than snowflake) was chosen to keep BI query patterns
simple and fast: both dimensions are fully denormalized (e.g., `dim_products`
embeds category/subcategory rather than normalizing them into a separate
category table), which trades some redundancy for join simplicity in Power BI.
See [Architecture Decision Record](architecture_decision_record.md) for the
full comparison against a snowflake alternative *(planned — Phase 2)*.