# Cymbal Pets — Sales Diagnostic, dbt Semantic Layer & BigQuery ML Forecast

End-to-end Analytics Engineering & Data Science solution for the **Cymbal Pets** (`balmy-hologram-516108-g4.cymbal_pets`) challenge answering: ***"Which department has what exact problem?"***

---

## Executive Findings

- **Core Retail (B2C) is healthy:** Retail AOV held steady at **\$109.74** in Jan 2025 (vs. **\$110.10** in Dec 2024) with **37.32% Gross Margin**, bouncing back to **\$110.72** in Feb 2025.
- **Primary Root Cause (Marketing Ops & B2B Sales):** The Jan 2025 blended AOV drop (**-6.68%**, \$110.10 → \$102.74) was driven by **100 newly onboarded Business accounts** placing **25,000 orders** in 31 days (~250 orders/account) under promo `BIGORDER25` (`PROMO-B2BWHOLESALE`, 25% off, `min_order_quantity = 2`, **no minimum dollar spend**; `BIZWELCOME` has 0 rows in live DB). **91.96%** of B2B orders were under **\$150**, pulling B2B AOV down to **\$75.72** and compressing B2B Gross Margin to **14.76%** (\$631,374 discount giveaway).
- **Forecasted Impact (BigQuery ML `AI.FORECAST` / TimesFM 2.5, 95% CI):** Enforcing a **\$150 Minimum Order Value (MOV)** on B2B lifts 30-day forecasted B2B Daily AOV from **\$74.92** (`[$68.67, $79.83]`) to **\$180.05** (`[$172.91, $187.95]`, **+140.3% / +\$105.13/order**) and narrows blended AOV 95% CI width by **11.2%**.

---

## Repository Structure

```text
.
├── docs/
│   └── metrics_spec.md                     # Core KPI formulas, grain & cross-source reconciliation rules
├── sql/
│   ├── 01_metrics_check.sql                # Cost-optimized cross-source KPI check (BigQuery + Cloud SQL + GCS)
│   └── 04_forecast.sql                     # Native BigQuery ML AI.FORECAST (30-day AOV, 2 scenarios, 95% CI)
├── dbt_project/
│   ├── dbt_project.yml                     # dbt BigQuery project configuration
│   ├── packages.yml                        # dbt_utils dependency
│   ├── profiles.yml                        # BigQuery OAuth target (balmy-hologram-516108-g4.cymbal_pets)
│   └── models/
│       ├── staging/                        # stg_orders.sql, stg_order_items.sql, stg_customers.sql, sources.yml
│       ├── marts/                          # fct_customer_orders.sql (incremental, partitioned, clustered, QUALIFY), schema.yml
│       └── semantic/                       # metrics.yml (entities, measures, time_spine, retail_aov), metricflow_time_spine.sql
├── .github/workflows/
│   └── dbt_ci.yml                          # GitHub Actions CI (dbt deps + dbt build)
├── logs/
│   ├── bq_dryrun.txt                       # Live BigQuery dry-run bytes processed (Task 01 & Task 04)
│   ├── dbt_run_results.json                # Real dbt build output (24/24 PASS, 0 ERROR)
│   └── ci_run.log                          # Full CI execution log (exit = 0)
└── reports/
    ├── sales_diagnostic.ipynb              # Executed diagnostic notebook connected directly to fct_customer_orders
    └── executive_memo.md                   # Quantified action plan, thresholds & departmental ownership
```

---

## Verification Summary

| Check | Result | Artifact |
|---|---|---|
| Task 01 SQL Dry-Run | **198,866,375 bytes (189.65 MB)** | `logs/bq_dryrun.txt` |
| Task 02 `dbt deps && dbt build` | **24/24 PASS, 0 WARN, 0 ERROR** (`exit = 0`) | `logs/dbt_run_results.json`, `logs/ci_run.log` |
| Task 03 Diagnostic Notebook | Executed live against `cymbal_pets.fct_customer_orders` with embedded charts | `reports/sales_diagnostic.ipynb` |
| Task 04 BQML Forecast Dry-Run | **35,187,933 bytes (33.56 MB)**, full 95% CI bounds | `sql/04_forecast.sql`, `logs/bq_dryrun.txt` |
| Zero `SELECT *` Policy | **0 occurrences** across all tracked SQL files | All `*.sql` |

---

## Quick Reproduction

```bash
# 1. Run dbt pipeline (models + data tests + semantic layer)
cd dbt_project
dbt deps --profiles-dir .
dbt build --profiles-dir . --full-refresh

# 2. Validate BigQuery SQL cost (dry-run)
bq --project_id=balmy-hologram-516108-g4 query --use_legacy_sql=false --dry_run < sql/01_metrics_check.sql
bq --project_id=balmy-hologram-516108-g4 query --use_legacy_sql=false --dry_run < sql/04_forecast.sql
```
