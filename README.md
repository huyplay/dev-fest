# Cymbal Pets — Sales Diagnostic, Governed dbt Semantic Layer & BigQuery ML Forecasting

[![BigQuery](https://img.shields.io/badge/Google%20BigQuery-Standard%20SQL-4285F4?logo=googlebigquery&logoColor=white)](#architecture--data-flow)
[![dbt Core](https://img.shields.io/badge/dbt%20Core-1.12.7%20%7C%2024%2F24%20PASS-FF694B?logo=dbt&logoColor=white)](#task-02--dbt-data-modeling-semantic-layer--cicd)
[![BigQuery ML](https://img.shields.io/badge/BigQuery%20ML-AI.FORECAST%20(TimesFM%202.5)-34A853?logo=googlecloud&logoColor=white)](#task-04--30-day-bigquery-ml-forecast--executive-action-plan)
[![CI Status](https://img.shields.io/badge/dbt%20CI-exit%20%3D%200-brightgreen)](#verification--compliance-checklist)

End-to-end **Analytics Engineering & Data Science** solution for the **Cymbal Pets** (`balmy-hologram-516108-g4.cymbal_pets`) analytics challenge, answering the Sales leadership question:

> ***"Which exact department is facing what exact problem?"***

---

## Table of Contents
1. [Executive Answer & Key Findings](#executive-answer--key-findings)
2. [Architecture & Data Flow](#architecture--data-flow)
3. [Repository Structure & Deliverables Map](#repository-structure--deliverables-map)
4. [Task-by-Task Technical Summary](#task-by-task-technical-summary)
5. [Verification & Compliance Checklist](#verification--compliance-checklist)
6. [Quickstart & Reproduction](#quickstart--reproduction)

---

## Executive Answer & Key Findings

**Core Retail (B2C) is NOT broken.** The sudden **-6.68% company-wide AOV drop** in January 2025 (**\$110.10 → \$102.74**, -\$7.36/order) was caused by two distinct operational & governance failures:

1. **Marketing Ops & B2B Sales (Primary Commercial Root Cause):**
   - Launched the Jan 2025 B2B wholesale campaign (`BIGORDER25` / *B2B Wholesale Push*, 25% off; operationally corresponding to `BIZWELCOME` referenced in stakeholder briefs, which has `0` rows in live BigQuery) with **`min_order_quantity = 2` and NO minimum dollar spend (MOV)**.
   - Just **100 newly signed-up Business accounts** (`2025-01-01` – `2025-01-28`) placed **25,000 orders in 31 days** (~250 orders/account/month, avg 5.0 units).
   - **91.96%** of B2B orders (`22,991 / 25,000`) were **under \$150**, dragging B2B AOV to **\$75.72**, slashing B2B Gross Margin to **14.76%** (vs. **37.32%** Retail), and leaking **\$631,374** in discounts (**\$583,510** on `BIGORDER25` alone).
2. **BI / Analytics Governance (Reporting Root Cause):**
   - Legacy dashboards blended `B2B-Wholesale` (20.59% of Jan orders) into the same AOV KPI as Retail (`Online` + `Offline`), creating a **Simpson's Paradox** mix-shift illusion.
   - In reality, **Retail AOV stayed flat at \$109.74** (-0.33% MoM vs. Dec's \$110.10) and rebounded immediately to **\$110.72** in Feb 2025 after the promo ended.

| Period / Segment | Orders | Order Mix | Net Revenue | AOV | % Orders < \$150 | Gross Margin % |
|---|---:|---:|---:|---:|---:|---:|
| **Retail (Dec 2024 Baseline)** | 110,274 | 100.00% | \$12,140,942 | **\$110.10** | 75.1% | 37.3% |
| **Retail (Jan 2025 — Online + Offline)** | 96,439 | 79.41% | \$10,583,105 | **\$109.74** | 75.3% | **37.32%** |
| **B2B-Wholesale (`BIGORDER25`, Jan 2025)** | 23,058 | 18.99% | \$1,749,465 | **\$75.87** | **91.89%** | **14.76%** |
| **B2B-Wholesale (No Promo, Jan 2025)** | 1,942 | 1.60% | \$143,503 | **\$73.89** | **92.89%** | **14.81%** |
| **Company Blended (Jan 2025)** | **121,439** | **100.00%** | **\$12,476,073** | **\$102.74** | 78.7% | 33.90% |
| **Retail (Feb 1–16, 2025)** | 35,368 | 100.00% | \$3,916,048 | **\$110.72** | — | 37.3% |

---

## Architecture & Data Flow

```mermaid
flowchart LR
    subgraph Sources["Cross-System Data Sources"]
        BQ["BigQuery: cymbal_pets<br/>orders (1.97M) & order_items (4.37M)"]
        SQL["Cloud SQL PostgreSQL 15<br/>customers (92.1K) & products (206)"]
        GCS["GCS Bucket<br/>promo_events.json (3 campaigns)"]
    end

    subgraph dbt["dbt Core 1.12 Transformation & Governance"]
        STG["Staging Layer<br/>stg_orders, stg_order_items, stg_customers"]
        MART["Incremental Mart: cymbal_pets.fct_customer_orders<br/>Partitioned (MONTH) | Clustered | QUALIFY ROW_NUMBER()"]
        SEM["Semantic Layer (metrics.yml)<br/>entities, measures, time_spine, retail_aov vs b2b_aov"]
    end

    subgraph Analytics["Analytics, ML & Decisioning"]
        NB["Task 03: sales_diagnostic.ipynb<br/>Symptom -> Segmentation -> Evidence -> Root Cause"]
        ML["Task 04: BigQuery ML AI.FORECAST<br/>TimesFM 2.5 | 30-Day AOV | 95% CI"]
        MEMO["Executive Memo<br/>Quantified Actions, Thresholds & Owners"]
    end

    BQ --> STG
    SQL -->|EXTERNAL_QUERY| STG
    GCS --> MART
    STG --> MART
    MART --> SEM
    MART --> NB
    MART --> ML
    NB --> MEMO
    ML --> MEMO
```

---

## Repository Structure & Deliverables Map

All 14 mandatory deliverables are placed at the exact required paths and verified against live BigQuery & dbt runs:

```text
.
├── README.md                                        # Project overview, architecture & reproduction guide
├── requirements.txt                                 # Pinned Python / dbt / Jupyter dependencies
├── .github/
│   └── workflows/
│       └── dbt_ci.yml                               # GitHub Actions CI pipeline (dbt deps + dbt build)
├── docs/
│   └── metrics_spec.md                              # Task 01: Core KPI formulas, grain & reconciliation rules
├── sql/
│   ├── 01_metrics_check.sql                         # Task 01: Cross-source KPI & margin reconciliation SQL
│   └── 04_forecast.sql                              # Task 04: Native BigQuery ML AI.FORECAST (30d, 95% CI)
├── dbt_project/
│   ├── dbt_project.yml                              # Task 02: dbt BigQuery project configuration
│   ├── packages.yml                                 # dbt_utils package specification
│   ├── profiles.yml                                 # BigQuery OAuth target profile
│   ├── macros/
│   │   └── generate_schema_name.sql                 # Clean schema routing (marts -> cymbal_pets)
│   └── models/
│       ├── staging/
│       │   ├── sources.yml                          # Upstream BigQuery source tests (unique, not_null)
│       │   ├── stg_orders.sql                       # Task 02: Cleaned orders + early partition filter
│       │   ├── stg_order_items.sql                  # Line-item validation & numeric casting
│       │   └── stg_customers.sql                    # Materialized Cloud SQL customer master
│       ├── marts/
│       │   ├── fct_customer_orders.sql              # Task 02: Incremental mart + QUALIFY fan-out fix
│       │   └── schema.yml                           # Task 02: unique & not_null tests on order_id
│       └── semantic/
│           ├── metricflow_time_spine.sql            # Daily time spine (2023–2026)
│           └── metrics.yml                          # Task 02: entities, measures, time_spine, retail_aov
├── logs/
│   ├── bq_dryrun.txt                                # Task 01 & 04: Live BigQuery dry-run byte counts
│   ├── dbt_run_results.json                         # Task 02: Real dbt build output (24/24 PASS)
│   └── ci_run.log                                   # Task 02: Full CI execution log (exit = 0)
└── reports/
    ├── sales_diagnostic.ipynb                       # Task 03: Executed diagnostic notebook with charts
    └── executive_memo.md                            # Task 04: Executive recommendations & action plan
```

---

## Task-by-Task Technical Summary

### Task 01 — Metric Spec, Cross-Source Reconciliation & SQL Tuning
- **[docs/metrics_spec.md](docs/metrics_spec.md):** Formal mathematical definitions (numerator/denominator, grain, filters) for `Net Revenue`, `AOV` (`Blended`, `Retail`, `B2B`), `B2B/B2C Mix`, and `Promo Rate`, plus cross-system reconciliation rules across BigQuery, Cloud SQL (`LEFT JOIN` preserving 640,900 Guest B2C orders), and GCS (`promo_events.json` fan-out control).
- **[sql/01_metrics_check.sql](sql/01_metrics_check.sql):** Zero wildcard scans (no `SELECT *`), early partition/date filtering (`order_date >= DATE '2024-07-01'`) in CTE 1, pre-aggregated `order_items`, and `QUALIFY ROW_NUMBER()` deduplication.
- **Dry-run verified ([logs/bq_dryrun.txt](logs/bq_dryrun.txt)):** `198,866,375 bytes` (**189.65 MB**).

### Task 02 — dbt Data Modeling, Semantic Layer & CI/CD
- **Staging & Mart Models:** `stg_orders.sql` standardizes types and prunes early; `fct_customer_orders.sql` uses `materialized='incremental'` (`merge` on `order_id`), `partition_by` (`order_date`, `MONTH`), `cluster_by` (`is_b2b`, `customer_segment`, `order_type`, `customer_id`), and `QUALIFY ROW_NUMBER()` to eliminate 1:N `promo_events` fan-out while preserving strict 1-row-per-order grain (`1,970,000` rows).
- **Data Quality & Semantic Layer:** `schema.yml` enforces `unique` and `not_null` on `order_id`; `metrics.yml` defines `entities`, `dimensions`, `measures`, `time_spine`, and governed `retail_aov` strictly isolated from B2B.
- **Live Execution & CI:** `.github/workflows/dbt_ci.yml` runs `dbt deps` + `dbt build`. Live execution achieved **24/24 PASS, 0 WARN, 0 ERROR, `exit = 0`** ([logs/dbt_run_results.json](logs/dbt_run_results.json), [logs/ci_run.log](logs/ci_run.log)).

### Task 03 — Deep-Dive Diagnostic Report
- **[reports/sales_diagnostic.ipynb](reports/sales_diagnostic.ipynb):** Executed directly against `balmy-hologram-516108-g4.cymbal_pets.fct_customer_orders` following **Symptom → Segmentation → Evidence → Root Cause**, with embedded Matplotlib/Seaborn charts proving Simpson's Paradox mix-shift, `< $150` B2B order concentration (91.96%), and Gross Margin erosion (14.76% vs. 37.32%).

### Task 04 — 30-Day BigQuery ML Forecast & Executive Action Plan
- **[sql/04_forecast.sql](sql/04_forecast.sql):** Native BigQuery ML `AI.FORECAST` (`TimesFM 2.5`) on `cymbal_pets.fct_customer_orders` with full 95% confidence intervals (`prediction_interval_lower_bound`, `prediction_interval_upper_bound`). Dry-run verified: `35,187,933 bytes` (**33.56 MB**).

| Forecast Segment | Scenario | 30-Day Avg AOV | 95% CI Lower | 95% CI Upper | Lift vs. Baseline |
|---|---|---:|---:|---:|---|
| **B2B Only** (`2025-02-01` – `2025-03-02`) | Scenario 1: Current Voucher Policy | **\$74.92** | \$68.67 | \$79.83 | Baseline |
| **B2B Only** (`2025-02-01` – `2025-03-02`) | Scenario 2: **\$150 B2B MOV** | **\$180.05** | \$172.91 | \$187.95 | **+\$105.13/order (+140.3%)** |
| **All Blended** (`2025-02-17` – `2025-03-18`) | Scenario 1: Current Voucher Policy | **\$110.29** | \$106.30 | \$114.65 | CI width \$8.34 |
| **All Blended** (`2025-02-17` – `2025-03-18`) | Scenario 2: **\$150 B2B MOV** | **\$110.30** | \$106.57 | \$113.98 | **-11.2% narrower CI (\$7.41)** |

- **[reports/executive_memo.md](reports/executive_memo.md):** Quantified next steps (**\$350K–\$450K/month** discount savings, **+10 pts** B2B margin recovery to **25%+**), automated checkout guardrails, alert thresholds (`retail_aov < $106.50`, `b2b_aov < $172.90`), and clear ownership across **Marketing Ops**, **Sales (B2B Ops)**, and **Product / Analytics Engineering**.

---

## Verification & Compliance Checklist

- [x] **All 14 mandatory files** present at exact required paths.
- [x] **Zero `SELECT *`** across all tracked `.sql` files (verified via automated regex audit).
- [x] **Primary key integrity preserved:** `unique` and `not_null` tests active and passing on `order_id` (`fct_customer_orders`).
- [x] **Real execution logs only:** Live BigQuery dry-run byte counts (`logs/bq_dryrun.txt`), live `dbt build` results (`logs/dbt_run_results.json`, 24/24 PASS), and live CI log (`logs/ci_run.log`, `exit = 0`).
- [x] **95% prediction intervals complete:** Both `prediction_interval_lower_bound` and `prediction_interval_upper_bound` output in `sql/04_forecast.sql` and summarized in `reports/executive_memo.md`.

---

## Quickstart & Reproduction

```bash
# 1. Create virtual environment and install dependencies
python -m venv .venv
source .venv/bin/activate   # Windows: .\.venv\Scripts\Activate.ps1
pip install -r requirements.txt

# 2. Authenticate with Google Cloud ADC
gcloud auth application-default login

# 3. Run dbt dependencies, incremental models, and data quality tests
cd dbt_project
dbt deps --profiles-dir .
dbt build --profiles-dir . --full-refresh

# 4. Dry-run BigQuery SQL scripts (with attribution label)
cd ..
bq --project_id=balmy-hologram-516108-g4 query --use_legacy_sql=false --dry_run --label datacloud:antigravity < sql/01_metrics_check.sql
bq --project_id=balmy-hologram-516108-g4 query --use_legacy_sql=false --dry_run --label datacloud:antigravity < sql/04_forecast.sql

# 5. Re-execute the diagnostic notebook against live BigQuery
jupyter nbconvert --to notebook --execute --inplace reports/sales_diagnostic.ipynb
```
