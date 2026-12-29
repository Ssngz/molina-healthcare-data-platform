-- Silver Staging Model: Cleans & deduplicates Bronze insurance claims to 1 latest row per claim_id
-- Target (from dbt_project.yml): MOLINA_REFINED_DB.CLINICAL.STG_CLAIMS (VIEW)

WITH source_claims AS (                                     -- CTE 1: Pulls raw claim rows via our _sources.yml Address Book
    SELECT
        CLAIM_ID,                                           -- Business key for each insurance claim (e.g., CLM-9001)
        ENCOUNTER_ID,                                       -- Foreign key linking this claim to a hospital visit (e.g., ENC-5001)
        PATIENT_ID,                                         -- Foreign key linking this claim to a patient (e.g., PAT-1001)
        SERVICE_DATE,                                       -- Calendar date when the medical service occurred
        BILLED_AMOUNT,                                      -- Total amount charged by the hospital
        PAID_AMOUNT,                                        -- Amount paid by Molina insurance after adjudication
        CLAIM_STATUS,                                       -- Raw status text (e.g., Adjudicated, Pending, Denied)
        UPDATED_AT,                                         -- Source EHR last-modified timestamp (used for deduplication)
        SOURCE_FILE_NAME,                                   -- Audit column: exact Azure Parquet file path
        FILE_ROW_NUMBER,                                    -- Audit column: row position inside the Parquet file
        INGESTION_TIMESTAMP                                 -- Audit column: timestamp when Snowflake COPY INTO loaded the row
    FROM {{ source('molina_ehr_bronze', 'raw_claims') }}    -- Resolves to MOLINA_RAW_DB.EHR.RAW_CLAIMS
),

cleaned_and_deduplicated AS (                               -- CTE 2: Standardizes text/currency and keeps strictly the latest version per claim
    SELECT
        TRIM(CLAIM_ID)                             AS claim_id,            -- Removes accidental leading/trailing spaces
        TRIM(ENCOUNTER_ID)                         AS encounter_id,        -- Clean encounter foreign key for joining downstream
        TRIM(PATIENT_ID)                           AS patient_id,          -- Clean patient foreign key for joining downstream
        SERVICE_DATE                               AS service_date,        -- Preserves DATE data type
        CAST(COALESCE(BILLED_AMOUNT, 0) AS NUMBER(12, 2)) AS billed_amount,-- Defaults any NULL bill to 0.00 with exact 2-decimal precision
        CAST(COALESCE(PAID_AMOUNT, 0)   AS NUMBER(12, 2)) AS paid_amount,  -- Defaults any NULL payout to 0.00 with exact 2-decimal precision
        UPPER(TRIM(CLAIM_STATUS))                  AS claim_status,        -- Standardizes status casing (e.g., 'ADJUDICATED', 'PENDING')
        UPDATED_AT                                 AS updated_at,          -- Source system change timestamp
        SOURCE_FILE_NAME                           AS source_file_name,    -- Preserves ADLS Gen2 file lineage
        FILE_ROW_NUMBER                            AS file_row_number,     -- Preserves row lineage
        INGESTION_TIMESTAMP                        AS ingestion_timestamp  -- Preserves Bronze load timestamp
    FROM source_claims
    WHERE CLAIM_ID IS NOT NULL                              -- Drops any corrupt blank-key rows defensively
    QUALIFY ROW_NUMBER() OVER (                             -- Snowflake window filter: ranks duplicate claim updates
        PARTITION BY TRIM(CLAIM_ID)                         -- Groups all Bronze versions of the same claim_id together
        ORDER BY UPDATED_AT DESC,                           -- Rank 1 = newest adjudication update
                 INGESTION_TIMESTAMP DESC                   -- Tiebreaker if two files share the exact same UPDATED_AT
    ) = 1                                                   -- Keeps strictly Rank 1 (latest status per claim)
)

SELECT * FROM cleaned_and_deduplicated                      -- Final output built as a VIEW in MOLINA_REFINED_DB.CLINICAL
