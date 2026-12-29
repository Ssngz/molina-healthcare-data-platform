-- Silver Staging Model: Cleans & deduplicates Bronze hospital encounters to 1 latest row per encounter_id
-- Target (from dbt_project.yml): MOLINA_REFINED_DB.CLINICAL.STG_ENCOUNTERS (VIEW)

WITH source_encounters AS (                                 -- CTE 1: Pulls raw encounter rows via _sources.yml
    SELECT
        ENCOUNTER_ID,                                       -- Business key for each hospital visit (e.g., ENC-5001)
        PATIENT_ID,                                         -- Foreign key linking this visit to a patient (e.g., PAT-1001)
        ADMISSION_DATE,                                     -- Timestamp when the patient was admitted
        DISCHARGE_DATE,                                     -- Timestamp when discharged (NULL allowed for active ICU stays)
        ADMISSION_TYPE,                                     -- Raw visit type (e.g., Emergency, Inpatient, Outpatient)
        PRIMARY_ICD10_CODE,                                 -- Standardized diagnosis code (e.g., I10, J18.9)
        DEPARTMENT,                                         -- Hospital department (e.g., ICU, Cardiology)
        UPDATED_AT,                                         -- Source EHR last-modified timestamp (used for deduplication)
        SOURCE_FILE_NAME,                                   -- Audit column: exact Azure Parquet file path
        FILE_ROW_NUMBER,                                    -- Audit column: row position inside the Parquet file
        INGESTION_TIMESTAMP                                 -- Audit column: timestamp when Snowflake COPY INTO loaded the row
    FROM {{ source('molina_ehr_bronze', 'raw_encounters') }}-- Resolves to MOLINA_RAW_DB.EHR.RAW_ENCOUNTERS
),

cleaned_and_deduplicated AS (                               -- CTE 2: Standardizes text and keeps strictly 1 latest row per visit
    SELECT
        TRIM(ENCOUNTER_ID)              AS encounter_id,        -- Removes accidental leading/trailing spaces
        TRIM(PATIENT_ID)                AS patient_id,          -- Clean patient foreign key for joining downstream
        ADMISSION_DATE                  AS admission_date,      -- Preserves TIMESTAMP_NTZ admission time
        DISCHARGE_DATE                  AS discharge_date,      -- Preserves TIMESTAMP_NTZ discharge time (NULL if still admitted)
        UPPER(TRIM(ADMISSION_TYPE))     AS admission_type,      -- Uppercases visit type for consistent filtering
        UPPER(TRIM(PRIMARY_ICD10_CODE)) AS primary_icd10_code,  -- Standardizes ICD-10 code to uppercase
        INITCAP(TRIM(DEPARTMENT))       AS department,          -- Clean title-case department name
        UPDATED_AT                      AS updated_at,          -- Source system change timestamp
        SOURCE_FILE_NAME                AS source_file_name,    -- Preserves ADLS Gen2 file lineage
        FILE_ROW_NUMBER                 AS file_row_number,     -- Preserves row lineage
        INGESTION_TIMESTAMP             AS ingestion_timestamp  -- Preserves Bronze load timestamp
    FROM source_encounters
    WHERE ENCOUNTER_ID IS NOT NULL                          -- Drops any corrupt blank-key rows defensively
    QUALIFY ROW_NUMBER() OVER (                             -- Snowflake window filter: ranks duplicate versions per encounter
        PARTITION BY TRIM(ENCOUNTER_ID)                     -- Groups all Bronze versions of the same encounter together
        ORDER BY UPDATED_AT DESC,                           -- Rank 1 = newest EHR update
                 INGESTION_TIMESTAMP DESC                   -- Tiebreaker if two files share the exact same UPDATED_AT
    ) = 1                                                   -- Keeps strictly Rank 1 (latest state per encounter)
)

SELECT * FROM cleaned_and_deduplicated                      -- Final output built as a VIEW in MOLINA_REFINED_DB.CLINICAL
