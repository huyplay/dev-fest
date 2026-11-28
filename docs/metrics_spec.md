# Cymbal Pets — Metrics Specification & Cross-Source Reconciliation Guide

## 1. Purpose & Governance Scope
This specification defines the canonical business KPIs, mathematical formulas, grain definitions, filtering rules, and cross-system reconciliation standards for **Cymbal Pets** (`balmy-hologram-516108-g4.cymbal_pets`). It serves as the single source of truth for Analytics Engineering (`dbt`), BI dashboards (Semantic Layer), and Sales Diagnostic reporting.

---

## 2. Source Systems & Cross-System Grain
| System | Asset / URI | Primary Key / Grain | Role in KPI Calculation |
|---|---|---|---|
| **BigQuery** | `balmy-hologram-516108-g4.cymbal_pets.orders` | 1 row per `order_id` (`1,970,000` rows) | Order header, `order_date`, `order_type`, `promo_code`, `customer_id` |
| **BigQuery** | `balmy-hologram-516108-g4.cymbal_pets.order_items` | 1 row per `order_item_id` (`4,366,985` rows) | Line-item `quantity` and post-discount `price` (`unit_price * quantity` after discount) |
| **Cloud SQL (PostgreSQL 15)** | `cymbal_pets_ops.public.customers` (via `balmy-hologram-516108-g4.us.cymbal-pets-cloudsql`) | 1 row per `customer_id` (`92,100` rows) | `customer_type` (`Individual` vs `Business`), `loyalty_member`, `signup_date` |
| **Cloud SQL (PostgreSQL 15)** | `cymbal_pets_ops.public.products` (via `balmy-hologram-516108-g4.us.cymbal-pets-cloudsql`) | 1 row per `product_id` (`206` rows) | Catalog `price` (list price) and unit `cost` (COGS) for margin reconciliation |
| **Cloud Storage (GCS)** | `gs://balmy-hologram-516108-g4-cymbal-pets-raw/promo_events.json` | 1 record per `promo_id` (3 campaigns) | Promotional rules (`promo_code`, `discount_value`, `min_order_quantity`, `target_segment`, `channel`, `start_date`, `end_date`) |

---

## 3. Core KPI Definitions

### 3.1 Net Revenue (`net_revenue`)
- **Business Definition:** Total post-discount realized revenue from completed orders across all valid line items.
- **Mathematical Formula:**
  $$\text{Net Revenue} = \sum_{i \in \text{valid\_order\_items}} \text{order\_items.price}_i$$
  *(Note: Per schema metadata, `order_items.price` already reflects `unit_price * quantity` with applicable discounts deducted.)*
- **Grain:** Aggregated first to `order_id` (`order_revenue = SUM(price)`) before joining to order headers, then summed over the reporting period (`order_date`) and segment.
- **Filter Conditions:**
  - `orders.order_id IS NOT NULL`
  - `order_items.quantity > 0` and `order_items.price >= 0`
  - Partition filter applied on `order_date` in the first CTE to prevent full-table scans.

---

### 3.2 Average Order Value (`AOV`, `retail_aov`, `b2b_aov`)
- **Business Definition:** Mean net revenue per distinct order. Must **always** be computed as a ratio of sums (weighted average), never an unweighted average of daily averages.
- **Mathematical Formulas:**
  - **Blended AOV:**
    $$\text{Blended AOV} = \frac{\sum \text{order\_revenue}}{\text{COUNT}(\text{DISTINCT } \text{order\_id})}$$
  - **Retail AOV (`retail_aov` — Primary B2C Health Metric):**
    $$\text{Retail AOV} = \frac{\sum_{\text{is\_b2b\_order = FALSE}} \text{order\_revenue}}{\text{COUNT}(\text{DISTINCT } \text{order\_id} \mid \text{is\_b2b\_order = FALSE})}$$
  - **B2B Wholesale AOV (`b2b_aov`):**
    $$\text{B2B AOV} = \frac{\sum_{\text{is\_b2b\_order = TRUE}} \text{order\_revenue}}{\text{COUNT}(\text{DISTINCT } \text{order\_id} \mid \text{is\_b2b\_order = TRUE})}$$
- **Grain:** Strict **1 row per `order_id`** (`fct_customer_orders`).
- **Governance Rule:** Because B2B wholesale orders exhibit structurally different basket economics and promo mechanics, `retail_aov` is governed centrally in the dbt Semantic Layer (`is_b2b_order = FALSE`) to prevent Simpson's Paradox / channel mix-shift distortion in executive dashboards.

---

### 3.3 B2B / B2C Mix (`b2b_order_mix_pct`, `b2c_order_mix_pct`, `b2b_revenue_mix_pct`)
- **Business Definition:** Share of total orders (and net revenue) attributable to B2B Wholesale vs. B2C Retail segments.
- **Canonical Segment Classification (`is_b2b_order` / `customer_segment`):**
  - **B2B (`is_b2b_order = TRUE`, `customer_segment = 'B2B'`):**
    `order_type = 'B2B-Wholesale'` **OR** `customers.customer_type = 'Business'` **OR** `promo_code IN ('BIGORDER25', 'BIZWELCOME')`
  - **B2C / Retail (`is_b2b_order = FALSE`, `customer_segment = 'B2C'`):**
    All remaining orders (`order_type IN ('Online', 'Offline')` with `customer_type = 'Individual'` or `NULL` Guest checkout).
- **Mathematical Formulas:**
  $$\text{B2B Order Mix (\%)} = \frac{\text{COUNT}(\text{order\_id} \mid \text{is\_b2b\_order = TRUE})}{\text{COUNT}(\text{order\_id})} \times 100$$
  $$\text{B2C Order Mix (\%)} = \frac{\text{COUNT}(\text{order\_id} \mid \text{is\_b2b\_order = FALSE})}{\text{COUNT}(\text{order\_id})} \times 100 = 100\% - \text{B2B Order Mix (\%)}$$
  $$\text{B2B Revenue Mix (\%)} = \frac{\sum_{\text{is\_b2b\_order = TRUE}} \text{order\_revenue}}{\sum \text{order\_revenue}} \times 100$$
- **Grain:** Order-level (`order_id`), aggregated by month/day.

---

### 3.4 Promo Rate (`promo_rate_pct`)
- **Business Definition:** Percentage of distinct orders that had an explicit promotional voucher code applied at checkout.
- **Mathematical Formula:**
  $$\text{Promo Rate (\%)} = \frac{\text{COUNT}(\text{order\_id} \mid \text{NULLIF(TRIM(promo\_code), '') IS NOT NULL})}{\text{COUNT}(\text{order\_id})} \times 100$$
- **Segment Variant (`b2b_promo_rate_pct`):**
  $$\text{B2B Promo Rate (\%)} = \frac{\text{COUNT}(\text{order\_id} \mid \text{is\_b2b\_order = TRUE AND promo\_code IS NOT NULL})}{\text{COUNT}(\text{order\_id} \mid \text{is\_b2b\_order = TRUE})} \times 100$$
- **Grain:** Order-level (`order_id`).

---

### 3.5 Supporting Margin & Discount KPIs (Cross-Source Cloud SQL Reconciliation)
- **Gross List Revenue:** $\sum (\text{order\_items.quantity} \times \text{products.price})$
- **Implied Discount Value:** $\text{Gross List Revenue} - \text{Net Revenue}$
- **Total COGS:** $\sum (\text{order\_items.quantity} \times \text{products.cost})$
- **Gross Profit:** $\text{Net Revenue} - \text{Total COGS}$
- **Gross Margin (%):** $\frac{\text{Gross Profit}}{\text{Net Revenue}} \times 100$

---

## 4. Cross-Source Data Reconciliation Rules (BigQuery ↔ Cloud SQL ↔ GCS)

1. **Order-to-Line-Item Completeness (BigQuery `orders` ↔ `order_items`):**
   - Every `order_id` in `orders` MUST aggregate `order_items` first (`GROUP BY order_id`) before joining.
   - Tolerance: `0` duplicate `order_id` rows after join; `0` negative `price` or `quantity <= 0` rows.
2. **Customer Join Integrity (BigQuery `orders` ↔ Cloud SQL `public.customers`):**
   - `orders.customer_id` is `NULLABLE` (~32.5% of retail orders are Guest checkouts with `customer_id IS NULL`).
   - **Rule:** Always use `LEFT JOIN` (never `INNER JOIN`) so Guest orders (`640,900` historical retail orders) are **never dropped** from `Net Revenue` or `Retail AOV`.
   - Coalesce `NULL` `customer_type` to `'Guest'` (classified under `B2C` Retail).
   - Materialize `stg_customers` as a BigQuery table in dbt rather than querying Cloud SQL repeatedly at dashboard runtime to protect the `db-f1-micro` operational instance.
3. **Promo Campaign Fan-Out Prevention (BigQuery `orders` ↔ GCS `promo_events.json`):**
   - `promo_events.json` defines campaigns by `promo_code`, `channel`, and `[start_date, end_date]`. Multiple campaigns share `channel = 'Online'` (`PETSUMMER15`, `LOYAL10`).
   - **Rule:** When joining `orders` to `promo_events`, **strictly deduplicate to 1-row-per-order using `QUALIFY ROW_NUMBER() OVER (PARTITION BY o.order_id ORDER BY ...)`** (prioritizing exact `promo_code` match first, then `status = 'active'`, then latest `start_date`). Never use blind `SELECT DISTINCT`.
   - **Promo Code Audit Note:** Stakeholder communications referenced `BIZWELCOME`; reconciliation against live BigQuery `orders` and GCS `promo_events.json` confirms `0` rows for `BIZWELCOME` and `23,058` B2B orders under `BIGORDER25` (`PROMO-B2BWHOLESALE`, 25% off, `min_order_quantity = 2`). Both codes are tracked in governance rules for forward compatibility.
4. **Revenue & Margin Reconciliation (BigQuery `order_items` ↔ Cloud SQL `public.products`):**
   - Join `order_items.product_id = products.product_id` to validate discount depth (`1 - Net Revenue / Gross List Revenue`) against GCS `promo_events.discount_value` (expected ~25% for `BIGORDER25`) and compute Gross Margin %.
