{{
    config(
        materialized = "incremental",
        unique_key = "order_id",
        incremental_strategy = "merge",
        partition_by = {
            "field": "order_date",
            "data_type": "date",
            "granularity": "month"
        },
        cluster_by = ["is_b2b", "customer_segment", "order_type", "customer_id"],
        on_schema_change = "sync_all_columns"
    )
}}

WITH filtered_orders AS (
    SELECT
        order_id,
        customer_id,
        order_date,
        order_type,
        payment_method,
        promo_code,
        shipping_address_city,
        store_id,
        is_b2b_order_flag
    FROM {{ ref('stg_orders') }}
    {% if is_incremental() %}
    WHERE order_date >= (
        SELECT DATE_SUB(COALESCE(MAX(order_date), DATE '2023-01-01'), INTERVAL 3 DAY)
        FROM {{ this }}
    )
    {% endif %}
),

-- Pre-aggregate line items to strict 1-row-per-order grain before joining
order_item_totals AS (
    SELECT
        oi.order_id,
        SUM(oi.line_item_revenue) AS order_revenue,
        SUM(oi.quantity) AS total_units,
        COUNT(oi.order_item_id) AS line_item_count,
        COUNT(DISTINCT oi.product_id) AS distinct_product_count
    FROM {{ ref('stg_order_items') }} AS oi
    INNER JOIN filtered_orders AS fo
        ON oi.order_id = fo.order_id
    GROUP BY oi.order_id
),

customers AS (
    SELECT
        customer_id,
        customer_type,
        loyalty_member,
        address_city AS customer_city,
        address_state AS customer_state,
        signup_date AS customer_signup_date,
        is_b2b_customer
    FROM {{ ref('stg_customers') }}
),

-- Promotional metadata from gs://balmy-hologram-516108-g4-cymbal-pets-raw/promo_events.json
promo_events AS (
    SELECT
        'PROMO-SUMMER' AS promo_id,
        'PETSUMMER15' AS promo_code,
        'Summer Pet Care Sale' AS campaign_name,
        'percentage' AS discount_type,
        15 AS discount_value,
        DATE '2024-06-01' AS start_date,
        DATE '2024-06-30' AS end_date,
        'All' AS target_segment,
        1 AS min_order_quantity,
        'Online' AS channel,
        'completed' AS status
    UNION ALL
    SELECT
        'PROMO-B2BWHOLESALE',
        'BIGORDER25',
        'B2B Wholesale Push',
        'percentage',
        25,
        DATE '2025-01-01',
        DATE '2025-01-31',
        'B2B',
        2,
        'B2B-Wholesale',
        'active'
    UNION ALL
    SELECT
        'PROMO-LOYALTY',
        'LOYAL10',
        'Loyalty Member Holiday Bonus',
        'percentage',
        10,
        DATE '2024-12-15',
        DATE '2024-12-31',
        'Loyalty Members',
        1,
        'Online',
        'completed'
),

-- Join promo_events and eliminate 1:N fan-out via QUALIFY ROW_NUMBER() (never blind SELECT DISTINCT)
deduplicated_orders AS (
    SELECT
        o.order_id,
        o.customer_id,
        o.order_date,
        o.order_type,
        o.payment_method,
        o.promo_code,
        pe.promo_id,
        pe.campaign_name,
        pe.discount_type,
        pe.discount_value,
        pe.min_order_quantity AS promo_min_order_quantity,
        pe.status AS promo_status,
        o.shipping_address_city,
        o.store_id,
        (COALESCE(o.is_b2b_order_flag, FALSE) OR COALESCE(c.is_b2b_customer, FALSE)) AS is_b2b,
        CASE
            WHEN COALESCE(o.is_b2b_order_flag, FALSE) OR COALESCE(c.is_b2b_customer, FALSE)
                THEN 'B2B'
            ELSE 'B2C'
        END AS customer_segment,
        COALESCE(c.customer_type, 'Guest') AS customer_type,
        COALESCE(c.loyalty_member, FALSE) AS is_loyalty_member,
        c.customer_city,
        c.customer_state,
        c.customer_signup_date,
        COALESCE(oi.order_revenue, NUMERIC '0') AS order_revenue,
        COALESCE(oi.total_units, 0) AS total_units,
        COALESCE(oi.line_item_count, 0) AS line_item_count,
        COALESCE(oi.distinct_product_count, 0) AS distinct_product_count
    FROM filtered_orders AS o
    LEFT JOIN order_item_totals AS oi
        ON o.order_id = oi.order_id
    LEFT JOIN customers AS c
        ON o.customer_id = c.customer_id
    LEFT JOIN promo_events AS pe
        ON o.promo_code = pe.promo_code
        OR (
            o.promo_code IS NULL
            AND o.order_type = pe.channel
            AND o.order_date BETWEEN pe.start_date AND pe.end_date
        )
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY o.order_id
        ORDER BY
            CASE WHEN o.promo_code = pe.promo_code THEN 0 ELSE 1 END,
            CASE WHEN pe.status = 'active' THEN 0 ELSE 1 END,
            pe.start_date DESC,
            pe.promo_id ASC
    ) = 1
)

SELECT
    order_id,
    customer_id,
    order_date,
    order_type,
    payment_method,
    promo_code,
    promo_id,
    campaign_name,
    discount_type,
    discount_value,
    promo_min_order_quantity,
    promo_status,
    shipping_address_city,
    store_id,
    is_b2b,
    NOT is_b2b AS is_retail,
    customer_segment,
    customer_type,
    is_loyalty_member,
    customer_city,
    customer_state,
    customer_signup_date,
    order_revenue,
    total_units,
    line_item_count,
    distinct_product_count
FROM deduplicated_orders
