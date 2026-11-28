{{
    config(
        materialized = "table",
    )
}}

-- Materialized as a BigQuery table to avoid repeated federated scans against Cloud SQL (db-f1-micro)
WITH raw_customers AS (
    SELECT
        CAST(customer_id AS INT64) AS customer_id,
        NULLIF(TRIM(customer_type), '') AS customer_type,
        COALESCE(loyalty_member, FALSE) AS loyalty_member,
        NULLIF(TRIM(address_city), '') AS address_city,
        NULLIF(TRIM(address_state), '') AS address_state,
        CAST(signup_date AS DATE) AS signup_date
    FROM EXTERNAL_QUERY(
        '{{ var("cloudsql_connection_id") }}',
        '''
        SELECT
            customer_id,
            customer_type,
            loyalty_member,
            address_city,
            address_state,
            signup_date
        FROM public.customers
        '''
    )
    WHERE customer_id IS NOT NULL
)

SELECT
    customer_id,
    customer_type,
    loyalty_member,
    address_city,
    address_state,
    signup_date,
    CASE
        WHEN customer_type = 'Business' THEN TRUE
        ELSE FALSE
    END AS is_b2b_customer
FROM raw_customers
