{{
    config(
        materialized = "view",
    )
}}

WITH source_orders AS (
    -- Explicit column selection & early partition/date filter (no wildcard scans)
    SELECT
        CAST(order_id AS INT64) AS order_id,
        CAST(customer_id AS INT64) AS customer_id,
        CAST(order_date AS DATE) AS order_date,
        TRIM(CAST(order_type AS STRING)) AS order_type,
        TRIM(CAST(payment_method AS STRING)) AS payment_method,
        NULLIF(UPPER(TRIM(CAST(promo_code AS STRING))), '') AS promo_code,
        NULLIF(TRIM(CAST(shipping_address_city AS STRING)), '') AS shipping_address_city,
        CAST(store_id AS INT64) AS store_id
    FROM {{ source('cymbal_pets', 'orders') }}
    WHERE order_date >= DATE '{{ var("min_order_date") }}'
      AND order_id IS NOT NULL
)

SELECT
    order_id,
    customer_id,
    order_date,
    order_type,
    payment_method,
    promo_code,
    shipping_address_city,
    store_id,
    CASE
        WHEN order_type = 'B2B-Wholesale'
          OR promo_code IN ('BIGORDER25', 'BIZWELCOME')
            THEN TRUE
        ELSE FALSE
    END AS is_b2b_order_flag
FROM source_orders
