{{
    config(
        materialized='incremental',
        unique_key='encounter_id',
        incremental_strategy='merge',
        on_schema_change='sync_all_columns'
    )
}}

-- Gold Fact Table (INCREMENTAL MERGE): 1 row per hospital encounter with clinical KPIs & rolled-up claim financials
-- Target (from dbt_project.yml): MOLINA_ANALYTICS_DB.MARTS.FCT_CLINICAL_ENCOUNTERS (PHYSICAL TABLE)

WITH encounter_metrics AS (                                      -- Pulls from our ephemeral intermediate CTE (+ LOS macro!)
    SELECT
        encounter_id,
        patient_id,
        admission_date,
        discharge_date,
        admission_type,
        primary_icd10_code,
        department,
        length_of_stay_days,
        is_active_stay,
        days_since_last_discharge,
        is_30_day_readmission,
        claim_count,
        total_billed_amount,
        total_paid_amount,
        primary_claim_status,
        last_modified_at
    FROM {{ ref('int_encounter_clinical_metrics') }}
    {% if is_incremental() %}
    -- 30-day lookback window: catches late-arriving discharges & insurance claim adjudications
    WHERE last_modified_at >= DATEADD(
        'day',
        -30,
        (SELECT COALESCE(MAX(last_modified_at), '1900-01-01'::TIMESTAMP_NTZ) FROM {{ this }})
    )
    {% endif %}
),

patient_dim_ranges AS (                                          -- Prepares non-overlapping SCD-2 date windows for point-in-time joins
    SELECT
        patient_sk,
        patient_id,
        CASE
            WHEN ROW_NUMBER() OVER (PARTITION BY patient_id ORDER BY valid_from ASC) = 1
            THEN '1900-01-01'::TIMESTAMP_NTZ                     -- Backfills earliest version so historical visits prior to first snapshot match cleanly
            ELSE valid_from
        END                                                      AS effective_from,
        COALESCE(valid_to, '9999-12-31'::TIMESTAMP_NTZ)          AS effective_to
    FROM {{ ref('dim_patients') }}
)

SELECT
    {{ dbt_utils.generate_surrogate_key(['m.encounter_id']) }}   AS encounter_sk,        -- Surrogate primary key for Fact table
    m.encounter_id,                                                                      -- Natural business key (MERGE match key)
    p.patient_sk,                                                                        -- Point-in-time FK to Gold DIM_PATIENTS
    m.patient_id,
    CAST(TO_CHAR(m.admission_date, 'YYYYMMDD') AS NUMBER(8, 0))  AS admission_date_key,  -- BI integer date key (e.g., 20261201)
    m.admission_date,
    m.discharge_date,
    m.admission_type,
    m.primary_icd10_code,
    m.department,
    m.length_of_stay_days,
    m.is_active_stay,
    m.days_since_last_discharge,
    m.is_30_day_readmission,
    m.claim_count,
    m.total_billed_amount,
    m.total_paid_amount,
    CAST(m.total_billed_amount - m.total_paid_amount AS NUMBER(12, 2)) AS unpaid_balance_amount,
    m.primary_claim_status,
    m.last_modified_at,
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ                           AS dbt_loaded_at
FROM encounter_metrics m
LEFT JOIN patient_dim_ranges p
    ON  m.patient_id     = p.patient_id
    AND m.admission_date >= p.effective_from
    AND m.admission_date <  p.effective_to