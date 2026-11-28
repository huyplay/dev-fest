{{
    config(
        materialized = "table",
    )
}}

WITH days AS (
    SELECT
        day AS date_day
    FROM UNNEST(GENERATE_DATE_ARRAY(DATE '2023-01-01', DATE '2026-12-31', INTERVAL 1 DAY)) AS day
)

SELECT
    date_day
FROM days
