-- Silver Staging Model: Cleans & deduplicates Bronze patient records to 1 latest row per patient_id
-- Target (from dbt_project.yml): MOLINA_REFINED_DB.CLINICAL.STG_PATIENTS (VIEW)

WITH source_patients AS (                                 -- CTE 1: Pulls all raw rows from our Bronze source registered in _sources.yml
    SELECT
        PATIENT_ID,                                       -- Business key identifying each patient (e.g., PAT-1001)
        SSN,                                              -- HIPAA PHI identifier (will be masked in Gold later)
        FIRST_NAME,                                       -- Patient first name from EHR
        LAST_NAME,                                        -- Patient last name from EHR
        DATE_OF_BIRTH,                                    -- Patient birth date (HIPAA PHI)
        GENDER,                                           -- Raw gender text
        INSURANCE_PLAN,                                   -- Current Molina health plan name
        PCP_NAME,                                         -- Assigned Primary Care Physician
        CITY,                                             -- Patient city
        STATE_CODE,                                       -- 2-letter US state abbreviation
        UPDATED_AT,                                       -- Source EHR last-modified timestamp (used for deduplication)
        SOURCE_FILE_NAME,                                 -- Audit column: exact Azure Parquet file path
        FILE_ROW_NUMBER,                                  -- Audit column: row position inside the Parquet file
        INGESTION_TIMESTAMP                               -- Audit column: timestamp when Snowflake COPY INTO loaded the row
    FROM {{ source('molina_ehr_bronze', 'raw_patients') }}-- Jinja function resolving to MOLINA_RAW_DB.EHR.RAW_PATIENTS
),

cleaned_and_deduplicated AS (                             -- CTE 2: Standardizes formatting and keeps only the latest version of each patient
    SELECT
        TRIM(PATIENT_ID)                AS patient_id,          -- Removes accidental leading/trailing spaces
        TRIM(SSN)                       AS ssn,                 -- Keeps clean SSN string for downstream compliance tagging
        INITCAP(TRIM(FIRST_NAME))       AS first_name,          -- Standardizes capitalization (e.g., 'maria' -> 'Maria')
        INITCAP(TRIM(LAST_NAME))        AS last_name,           -- Standardizes last name capitalization
        DATE_OF_BIRTH                   AS date_of_birth,       -- Preserves DATE data type
        UPPER(TRIM(GENDER))             AS gender,              -- Standardizes gender casing consistently
        TRIM(INSURANCE_PLAN)            AS insurance_plan,      -- Clean insurance plan name
        TRIM(PCP_NAME)                  AS pcp_name,            -- Clean Primary Care Physician name
        INITCAP(TRIM(CITY))             AS city,                -- Standardizes city capitalization
        UPPER(TRIM(STATE_CODE))         AS state_code,          -- Ensures 2-letter uppercase state code (e.g., 'CA')
        UPDATED_AT                      AS updated_at,          -- Source system change timestamp
        SOURCE_FILE_NAME                AS source_file_name,    -- Preserves lineage back to ADLS Gen2 Parquet file
        FILE_ROW_NUMBER                 AS file_row_number,     -- Preserves source row lineage
        INGESTION_TIMESTAMP             AS ingestion_timestamp  -- Preserves Bronze load timestamp
    FROM source_patients
    WHERE PATIENT_ID IS NOT NULL                          -- Drops any corrupt blank-key rows defensively
    QUALIFY ROW_NUMBER() OVER (                           -- Snowflake window filter: ranks duplicate rows per patient
        PARTITION BY TRIM(PATIENT_ID)                     -- Groups all historical Bronze versions of the same patient together
        ORDER BY UPDATED_AT DESC,                         -- Rank 1 = newest source EHR update
                 INGESTION_TIMESTAMP DESC                 -- Tiebreaker if two files share the exact same UPDATED_AT
    ) = 1                                                 -- Keeps strictly Rank 1 (latest state per patient)
)

SELECT * FROM cleaned_and_deduplicated                    -- Final output materialized by dbt as a VIEW in MOLINA_REFINED_DB.CLINICAL
