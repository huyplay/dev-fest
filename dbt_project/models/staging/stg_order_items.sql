{{
    config(
        materialized = "view",
    )
}}

SELECT
    CAST(order_item_id AS INT64) AS order_item_id,
    CAST(order_id AS INT64) AS order_id,
    CAST(product_id AS INT64) AS product_id,
    CAST(quantity AS INT64) AS quantity,
    ROUND(CAST(price AS NUMERIC), 2) AS line_item_revenue
FROM {{ source('cymbal_pets', 'order_items') }}
WHERE order_item_id IS NOT NULL
  AND order_id IS NOT NULL
  AND quantity > 0
  AND price >= 0
