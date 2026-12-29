-- Custom Singular Data Test: Returns any medically impossible ICU vitals or invalid financial claim totals
-- Passes strictly when 0 violating rows are returned.

WITH invalid_vitals AS (
    SELECT
        'INVALID_VITAL_BOUND'                                    AS violation_type,
        patient_id,
        vital_metric                                             AS detail_key,
        CAST(min_vital_value AS VARCHAR) || ' .. ' || CAST(max_vital_value AS VARCHAR) AS detail_value
    FROM {{ ref('fct_icu_telemetry_hourly') }}
    WHERE (vital_metric = 'spo2_pct'       AND (min_vital_value < 0  OR max_vital_value > 100))
       OR (vital_metric = 'heart_rate_bpm' AND (min_vital_value < 20 OR max_vital_value > 250))
),

invalid_financials AS (
    SELECT
        'INVALID_FINANCIAL_TOTAL'                                AS violation_type,
        patient_id,
        encounter_id                                             AS detail_key,
        'billed=' || CAST(total_billed_amount AS VARCHAR) || ', paid=' || CAST(total_paid_amount AS VARCHAR) AS detail_value
    FROM {{ ref('fct_clinical_encounters') }}
    WHERE total_billed_amount < 0
       OR total_paid_amount < 0
       OR total_paid_amount > total_billed_amount
)

SELECT * FROM invalid_vitals
UNION ALL
SELECT * FROM invalid_financials