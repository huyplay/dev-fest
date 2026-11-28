-- =============================================================================
-- Task 04: 30-Day Daily AOV Forecast via Native BigQuery ML (AI.FORECAST / TimesFM 2.5)
-- =============================================================================
-- Source Mart: `balmy-hologram-516108-g4.cymbal_pets.fct_customer_orders`
-- Cost & Hygiene Rules:
--   1. Explicit column projection only (no wildcard scans).
--   2. Early partition pruning (`order_date >= DATE '2024-01-01'`) in first CTE.
--   3. Strict 95% confidence intervals (`prediction_interval_lower_bound`,
--      `prediction_interval_upper_bound`) across 2 operational scenarios:
--        - Scenario 1 (`baseline_current_vouchers`): Current voucher policy.
--        - Scenario 2 (`b2b_min_150_threshold`):     $150 minimum order value on B2B accounts.
-- =============================================================================

WITH base_orders AS (
    -- CTE 1: Partition-pruned read from dbt mart `cymbal_pets.fct_customer_orders`
    SELECT
        order_id,
        order_date,
        is_b2b,
        CAST(order_revenue AS FLOAT64) AS order_revenue
    FROM `balmy-hologram-516108-g4.cymbal_pets.fct_customer_orders`
    WHERE order_date >= DATE '2024-01-01'
),

daily_aov_scenarios AS (
    -- Scenario 1 (Blended): Keep current voucher policy as-is
    SELECT
        'All_Blended' AS segment,
        'baseline_current_vouchers' AS scenario,
        order_date,
        SAFE_DIVIDE(SUM(order_revenue), COUNT(order_id)) AS daily_aov
    FROM base_orders
    GROUP BY order_date

    UNION ALL

    -- Scenario 2 (Blended): Enforce $150 minimum order value for B2B accounts
    SELECT
        'All_Blended' AS segment,
        'b2b_min_150_threshold' AS scenario,
        order_date,
        SAFE_DIVIDE(SUM(order_revenue), COUNT(order_id)) AS daily_aov
    FROM base_orders
    WHERE NOT is_b2b OR order_revenue >= 150.0
    GROUP BY order_date

    UNION ALL

    -- Scenario 1 (B2B Only): Keep current voucher policy as-is
    SELECT
        'B2B_Only' AS segment,
        'baseline_current_vouchers' AS scenario,
        order_date,
        SAFE_DIVIDE(SUM(order_revenue), COUNT(order_id)) AS daily_aov
    FROM base_orders
    WHERE is_b2b
    GROUP BY order_date

    UNION ALL

    -- Scenario 2 (B2B Only): Enforce $150 minimum order value for B2B accounts
    SELECT
        'B2B_Only' AS segment,
        'b2b_min_150_threshold' AS scenario,
        order_date,
        SAFE_DIVIDE(SUM(order_revenue), COUNT(order_id)) AS daily_aov
    FROM base_orders
    WHERE is_b2b AND order_revenue >= 150.0
    GROUP BY order_date
)

SELECT
    segment,
    scenario,
    DATE(forecast_timestamp) AS forecast_date,
    ROUND(forecast_value, 2) AS forecast_aov,
    ROUND(prediction_interval_lower_bound, 2) AS prediction_interval_lower_bound,
    ROUND(prediction_interval_upper_bound, 2) AS prediction_interval_upper_bound,
    ROUND(prediction_interval_upper_bound - prediction_interval_lower_bound, 2) AS ci_width_95,
    confidence_level,
    ai_forecast_status
FROM AI.FORECAST(
    TABLE daily_aov_scenarios,
    data_col => 'daily_aov',
    timestamp_col => 'order_date',
    id_cols => ['segment', 'scenario'],
    horizon => 30,
    confidence_level => 0.95,
    model => 'TimesFM 2.5'
)
ORDER BY segment, scenario, forecast_date;
