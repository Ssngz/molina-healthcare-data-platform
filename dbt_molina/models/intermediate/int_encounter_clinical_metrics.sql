-- Silver Intermediate Model (EPHEMERAL): Joins encounters + pre-aggregated claims, calls LOS macro & flags 30-day readmissions
-- Materialization (from dbt_project.yml): ephemeral (compiled inline as a CTE; zero extra Snowflake objects created)

WITH encounters AS (
    SELECT
        encounter_id,
        patient_id,
        admission_date,
        discharge_date,
        admission_type,
        primary_icd10_code,
        department,
        updated_at                                               AS encounter_updated_at
    FROM {{ ref('stg_encounters') }}
),

encounter_readmissions AS (
    SELECT
        encounter_id,
        patient_id,
        admission_date,
        discharge_date,
        admission_type,
        primary_icd10_code,
        department,
        encounter_updated_at,
        {{ calculate_length_of_stay('admission_date', 'discharge_date') }} AS length_of_stay_days,
        CASE
            WHEN discharge_date IS NULL THEN TRUE
            ELSE FALSE
        END                                                      AS is_active_stay,
        LAG(discharge_date) OVER (
            PARTITION BY patient_id
            ORDER BY admission_date
        )                                                        AS previous_discharge_date
    FROM encounters
),

claims_by_encounter AS (
    SELECT
        encounter_id,
        COUNT(claim_id)                                          AS claim_count,
        SUM(billed_amount)                                       AS total_billed_amount,
        SUM(paid_amount)                                         AS total_paid_amount,
        MAX(claim_status)                                        AS primary_claim_status,
        MAX(updated_at)                                          AS latest_claim_updated_at
    FROM {{ ref('stg_claims') }}
    GROUP BY encounter_id
)

SELECT
    e.encounter_id,
    e.patient_id,
    e.admission_date,
    e.discharge_date,
    e.admission_type,
    e.primary_icd10_code,
    e.department,
    e.length_of_stay_days,
    e.is_active_stay,
    e.previous_discharge_date,
    DATEDIFF('day', e.previous_discharge_date, e.admission_date) AS days_since_last_discharge,
    CASE
        WHEN e.previous_discharge_date IS NOT NULL
             AND DATEDIFF('day', e.previous_discharge_date, e.admission_date) BETWEEN 0 AND 30
        THEN TRUE
        ELSE FALSE
    END                                                          AS is_30_day_readmission,
    COALESCE(c.claim_count, 0)                                   AS claim_count,
    CAST(COALESCE(c.total_billed_amount, 0) AS NUMBER(12, 2))    AS total_billed_amount,
    CAST(COALESCE(c.total_paid_amount, 0)   AS NUMBER(12, 2))    AS total_paid_amount,
    COALESCE(c.primary_claim_status, 'NO_CLAIM')                 AS primary_claim_status,
    GREATEST(
        e.encounter_updated_at,
        COALESCE(c.latest_claim_updated_at, e.encounter_updated_at)
    )                                                            AS last_modified_at
FROM encounter_readmissions e
LEFT JOIN claims_by_encounter c
    ON e.encounter_id = c.encounter_id