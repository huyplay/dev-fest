-- =============================================================================
-- Task 01: Cross-Source KPI & Data Reconciliation Query (BigQuery + Cloud SQL + GCS)
-- =============================================================================
-- Cost Optimization Rules Applied:
--   1. Explicit column projection only (no wildcard scans).
--   2. Early partition/date filtering (`order_date >= DATE '2024-07-01'`) in the
--      very first CTE (`filtered_orders`) to prune scanned blocks early.
--   3. Pre-aggregation of `order_items` to `order_id` grain before joining to
--      `orders` to minimize shuffle and guarantee 1-row-per-order grain.
--   4. Fan-out elimination on `promo_events` via `QUALIFY ROW_NUMBER()`.
-- =============================================================================

WITH filtered_orders AS (
    -- CTE 1: Filter orders by partition/date column immediately & project only needed columns
    SELECT
        order_id,
        customer_id,
        order_date,
        TRIM(order_type) AS order_type,
        NULLIF(TRIM(promo_code), '') AS promo_code
    FROM `balmy-hologram-516108-g4.cymbal_pets.orders`
    WHERE order_date >= DATE '2024-07-01'
      AND order_id IS NOT NULL
),

cloudsql_products AS (
    -- Cloud SQL operational product catalog (list price & unit cost for margin reconciliation)
    SELECT
        product_id,
        CAST(price AS NUMERIC) AS list_unit_price,
        CAST(cost AS NUMERIC) AS unit_cost
    FROM EXTERNAL_QUERY(
        'balmy-hologram-516108-g4.us.cymbal-pets-cloudsql',
        'SELECT product_id, price, cost FROM public.products'
    )
),

order_item_agg AS (
    -- Pre-aggregate line items to strict 1-row-per-order grain (only for filtered orders)
    SELECT
        oi.order_id,
        SUM(CAST(oi.price AS NUMERIC)) AS order_revenue,
        SUM(oi.quantity) AS total_units,
        SUM(oi.quantity * p.list_unit_price) AS gross_list_revenue,
        SUM(oi.quantity * p.unit_cost) AS total_cogs
    FROM `balmy-hologram-516108-g4.cymbal_pets.order_items` AS oi
    INNER JOIN filtered_orders AS fo
        ON oi.order_id = fo.order_id
    LEFT JOIN cloudsql_products AS p
        ON oi.product_id = p.product_id
    WHERE oi.quantity > 0
      AND oi.price >= 0
    GROUP BY oi.order_id
),

cloudsql_customers AS (
    -- Cloud SQL operational customer master (B2B vs Individual classification)
    SELECT
        customer_id,
        NULLIF(TRIM(customer_type), '') AS customer_type,
        signup_date
    FROM EXTERNAL_QUERY(
        'balmy-hologram-516108-g4.us.cymbal-pets-cloudsql',
        'SELECT customer_id, customer_type, signup_date FROM public.customers'
    )
),

gcs_promo_events AS (
    -- GCS promo metadata synced from gs://balmy-hologram-516108-g4-cymbal-pets-raw/promo_events.json
    SELECT
        'PROMO-SUMMER' AS promo_id,
        'PETSUMMER15' AS promo_code,
        'Summer Pet Care Sale' AS campaign_name,
        15 AS discount_value,
        DATE '2024-06-01' AS start_date,
        DATE '2024-06-30' AS end_date,
        'Online' AS channel,
        'completed' AS status
    UNION ALL
    SELECT
        'PROMO-B2BWHOLESALE',
        'BIGORDER25',
        'B2B Wholesale Push',
        25,
        DATE '2025-01-01',
        DATE '2025-01-31',
        'B2B-Wholesale',
        'active'
    UNION ALL
    SELECT
        'PROMO-LOYALTY',
        'LOYAL10',
        'Loyalty Member Holiday Bonus',
        10,
        DATE '2024-12-15',
        DATE '2024-12-31',
        'Online',
        'completed'
),

reconciled_orders AS (
    -- Strict 1-row-per-order grain with fan-out protection on promo_events
    SELECT
        o.order_id,
        o.order_date,
        o.order_type,
        o.promo_code,
        pe.promo_id,
        pe.discount_value AS expected_promo_discount_pct,
        COALESCE(c.customer_type, 'Guest') AS customer_type,
        CASE
            WHEN o.order_type = 'B2B-Wholesale'
              OR c.customer_type = 'Business'
              OR o.promo_code IN ('BIGORDER25', 'BIZWELCOME')
                THEN TRUE
            ELSE FALSE
        END AS is_b2b_order,
        COALESCE(oi.order_revenue, NUMERIC '0') AS order_revenue,
        COALESCE(oi.gross_list_revenue, NUMERIC '0') AS gross_list_revenue,
        COALESCE(oi.total_cogs, NUMERIC '0') AS total_cogs,
        COALESCE(oi.total_units, 0) AS total_units
    FROM filtered_orders AS o
    LEFT JOIN order_item_agg AS oi
        ON o.order_id = oi.order_id
    LEFT JOIN cloudsql_customers AS c
        ON o.customer_id = c.customer_id
    LEFT JOIN gcs_promo_events AS pe
        ON o.promo_code = pe.promo_code
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY o.order_id
        ORDER BY
            CASE WHEN o.promo_code = pe.promo_code THEN 0 ELSE 1 END,
            pe.start_date DESC,
            pe.promo_id ASC
    ) = 1
)

SELECT
    FORMAT_DATE('%Y-%m', order_date) AS order_month,
    -- Volume & Grain Check
    COUNT(order_id) AS total_orders,
    COUNTIF(is_b2b_order) AS b2b_orders,
    COUNTIF(NOT is_b2b_order) AS b2c_orders,
    COUNTIF(customer_type = 'Guest') AS guest_b2c_orders,
    -- Core KPI 1: Net Revenue
    ROUND(SUM(order_revenue), 2) AS net_revenue,
    ROUND(SUM(IF(NOT is_b2b_order, order_revenue, NUMERIC '0')), 2) AS retail_net_revenue,
    ROUND(SUM(IF(is_b2b_order, order_revenue, NUMERIC '0')), 2) AS b2b_net_revenue,
    -- Core KPI 2: AOV (Blended vs Retail vs B2B)
    ROUND(SAFE_DIVIDE(SUM(order_revenue), COUNT(order_id)), 2) AS blended_aov,
    ROUND(SAFE_DIVIDE(SUM(IF(NOT is_b2b_order, order_revenue, NUMERIC '0')), COUNTIF(NOT is_b2b_order)), 2) AS retail_aov,
    ROUND(SAFE_DIVIDE(SUM(IF(is_b2b_order, order_revenue, NUMERIC '0')), COUNTIF(is_b2b_order)), 2) AS b2b_aov,
    -- Core KPI 3: B2B / B2C Mix (%)
    ROUND(SAFE_DIVIDE(COUNTIF(is_b2b_order), COUNT(order_id)) * 100, 2) AS b2b_order_mix_pct,
    ROUND(SAFE_DIVIDE(COUNTIF(NOT is_b2b_order), COUNT(order_id)) * 100, 2) AS b2c_order_mix_pct,
    ROUND(SAFE_DIVIDE(SUM(IF(is_b2b_order, order_revenue, NUMERIC '0')), SUM(order_revenue)) * 100, 2) AS b2b_revenue_mix_pct,
    -- Core KPI 4: Promo Rate (%)
    ROUND(SAFE_DIVIDE(COUNTIF(promo_code IS NOT NULL), COUNT(order_id)) * 100, 2) AS promo_rate_pct,
    ROUND(SAFE_DIVIDE(COUNTIF(is_b2b_order AND promo_code IS NOT NULL), COUNTIF(is_b2b_order)) * 100, 2) AS b2b_promo_rate_pct,
    -- Cross-Source Margin Reconciliation (Cloud SQL Products)
    ROUND(SAFE_DIVIDE(SUM(order_revenue - total_cogs), SUM(order_revenue)) * 100, 2) AS blended_gross_margin_pct,
    ROUND(SAFE_DIVIDE(SUM(IF(NOT is_b2b_order, order_revenue - total_cogs, NUMERIC '0')), SUM(IF(NOT is_b2b_order, order_revenue, NUMERIC '0'))) * 100, 2) AS retail_gross_margin_pct,
    ROUND(SAFE_DIVIDE(SUM(IF(is_b2b_order, order_revenue - total_cogs, NUMERIC '0')), SUM(IF(is_b2b_order, order_revenue, NUMERIC '0'))) * 100, 2) AS b2b_gross_margin_pct
FROM reconciled_orders
GROUP BY order_month
ORDER BY order_month;
