{{
    config(
        materialized='table',
        cluster_by=['telemetry_date', 'patient_id']
    )
}}

-- Gold Fact Table (CLUSTERED): Hourly ICU bedside vital summaries unified with Gold DIM_PATIENTS
-- Target (from dbt_project.yml): MOLINA_ANALYTICS_DB.MARTS.FCT_ICU_TELEMETRY_HOURLY (PHYSICAL TABLE)

WITH hourly_vitals AS (                                          -- CTE 1: Roll up flattened ICU readings to 1 row per hour/patient/metric
    SELECT
        CAST(recorded_at AS DATE)                                AS telemetry_date,         -- Clustering Key #1 (low-cardinality date)
        DATE_TRUNC('hour', recorded_at)                          AS telemetry_hour,
        patient_id,                                                                         -- Clustering Key #2 (patient filter/join)
        hospital_unit,
        vital_metric,
        COUNT(*)                                                 AS reading_count,
        ROUND(MIN(vital_value), 2)                               AS min_vital_value,
        ROUND(AVG(vital_value), 2)                               AS avg_vital_value,
        ROUND(MAX(vital_value), 2)                               AS max_vital_value,
        SUM(CASE WHEN is_critical_reading THEN 1 ELSE 0 END)     AS critical_reading_count
    FROM {{ ref('stg_telemetry_events') }}
    GROUP BY
        CAST(recorded_at AS DATE),
        DATE_TRUNC('hour', recorded_at),
        patient_id,
        hospital_unit,
        vital_metric
),

patient_dim_ranges AS (                                          -- CTE 2: Non-overlapping SCD-2 windows for point-in-time patient_sk lookup
    SELECT
        patient_sk,
        patient_id,
        CASE
            WHEN ROW_NUMBER() OVER (PARTITION BY patient_id ORDER BY valid_from ASC) = 1
            THEN '1900-01-01'::TIMESTAMP_NTZ
            ELSE valid_from
        END                                                      AS effective_from,
        COALESCE(valid_to, '9999-12-31'::TIMESTAMP_NTZ)          AS effective_to
    FROM {{ ref('dim_patients') }}
)

SELECT
    {{ dbt_utils.generate_surrogate_key([
        'h.telemetry_hour',
        'h.patient_id',
        'h.hospital_unit',
        'h.vital_metric'
    ]) }}                                                        AS telemetry_hourly_sk,    -- Surrogate primary key
    h.telemetry_date,
    h.telemetry_hour,
    p.patient_sk,                                                                           -- FK connecting Track 2 ICU to Gold DIM_PATIENTS
    h.patient_id,
    h.hospital_unit,
    h.vital_metric,
    h.reading_count,
    h.min_vital_value,
    h.avg_vital_value,
    h.max_vital_value,
    h.critical_reading_count,
    CASE
        WHEN h.critical_reading_count > 0 THEN TRUE
        ELSE FALSE
    END                                                          AS has_critical_alert,
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ                           AS dbt_loaded_at
FROM hourly_vitals h
LEFT JOIN patient_dim_ranges p
    ON  h.patient_id     = p.patient_id
    AND h.telemetry_hour >= p.effective_from
    AND h.telemetry_hour <  p.effective_to