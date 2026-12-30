-- Gold Dimension Table (SCD Type-2): Complete patient demographic & insurance history for Power BI
-- Target (from dbt_project.yml): MOLINA_ANALYTICS_DB.MARTS.DIM_PATIENTS (PHYSICAL TABLE)
{{
    config(
        materialized='table',
        post_hook=[
            "ALTER TABLE {{ this }} MODIFY COLUMN SSN SET TAG MOLINA_ANALYTICS_DB.GOVERNANCE.HIPAA_PHI_CLASS = 'SSN'",
            "ALTER TABLE {{ this }} MODIFY COLUMN FIRST_NAME SET TAG MOLINA_ANALYTICS_DB.GOVERNANCE.HIPAA_PHI_CLASS = 'NAME'",
            "ALTER TABLE {{ this }} MODIFY COLUMN LAST_NAME SET TAG MOLINA_ANALYTICS_DB.GOVERNANCE.HIPAA_PHI_CLASS = 'NAME'",
            "ALTER TABLE {{ this }} MODIFY COLUMN FULL_NAME SET TAG MOLINA_ANALYTICS_DB.GOVERNANCE.HIPAA_PHI_CLASS = 'NAME'",
            "ALTER TABLE {{ this }} MODIFY COLUMN DATE_OF_BIRTH SET TAG MOLINA_ANALYTICS_DB.GOVERNANCE.HIPAA_PHI_CLASS = 'DOB'"
        ]
    )
}}

WITH patient_history AS (                                        -- Pulls all 6 SCD Type-2 rows (current + historical)
    SELECT
        patient_id,
        ssn,
        first_name,
        last_name,
        date_of_birth,
        gender,
        insurance_plan,
        pcp_name,
        city,
        state_code,
        updated_at,
        dbt_valid_from,
        dbt_valid_to
    FROM {{ ref('snap_patients') }}
)

SELECT
    {{ dbt_utils.generate_surrogate_key(['patient_id', 'dbt_valid_from']) }} AS patient_sk, -- Unique PK per patient version
    patient_id,                                                                             -- Natural business key (PAT-1001)
    ssn,                                                                                    -- HIPAA PHI (masked in Build #9)
    first_name,                                                                             -- HIPAA PHI (masked in Build #9)
    last_name,                                                                              -- HIPAA PHI (masked in Build #9)
    first_name || ' ' || last_name                                           AS full_name,
    date_of_birth,                                                                          -- HIPAA PHI (masked in Build #9)
    DATEDIFF('year', date_of_birth, CURRENT_DATE())                          AS patient_age_years,
    gender,
    insurance_plan,
    pcp_name,
    city,
    state_code,
    dbt_valid_from                                                           AS valid_from,
    dbt_valid_to                                                             AS valid_to,
    CASE
        WHEN dbt_valid_to IS NULL THEN TRUE
        ELSE FALSE
    END                                                                      AS is_current_record,
    updated_at                                                               AS source_updated_at
FROM patient_history