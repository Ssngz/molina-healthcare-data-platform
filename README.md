# Molina Healthcare End-to-End Cloud Data Platform

An end-to-end, HIPAA-governed healthcare data engineering platform built with **SQL Server, Azure Data Factory (ADF), ADLS Gen2, Snowflake, dbt Core, and GitHub Actions (Slim CI)**.

## Architecture Overview

```text
On-Prem SQL Server (MolinaEHR)               Bedside ICU Telemetry (JSON)
   │  [SHIR + Key Vault + Managed Identity]     │  [Event Grid → Storage Queue]
   ▼                                            ▼
Azure Data Factory (Metadata Parent–Child)   ADLS Gen2 (/raw-telemetry)
   │                                            │
   ▼                                            ▼
ADLS Gen2 (/raw-ehr — Parquet)               Snowpipe (AUTO_INGEST = TRUE)
   │  [Storage Integration + COPY INTO DAG]     │
   ▼                                            ▼
Snowflake Bronze (MOLINA_RAW_DB) ───────────────┘
   │                                            │
   │ [dbt Core on MOLINA_TRANSFORM_WH]          │ [Append-Only Stream + Serverless Task]
   ▼                                            ▼
Snowflake Silver (MOLINA_REFINED_DB)         Real-Time Alerts (ICU_VITAL_ALERTS < 60s)
   │  Staging Views • SCD Type-2 Snapshots
   ▼
Snowflake Gold (MOLINA_ANALYTICS_DB.MARTS)
   │  Star Schema (dim_patients, fct_clinical_encounters, fct_icu_telemetry_hourly)
   │  HIPAA Tag-Based Dynamic Masking • Secure Views • Row Access Policies • DMFs
   ▼
CI/CD: GitHub Actions dbt Core Slim CI (RSA Key-Pair Auth + state:modified+ --defer)
