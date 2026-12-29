-- Silver Staging Model: Unpacks nested ICU JSON arrays (100% of vitals: normal + critical) into flat relational rows
-- Target (from dbt_project.yml): MOLINA_REFINED_DB.CLINICAL.STG_TELEMETRY_EVENTS (VIEW)

WITH source_telemetry AS (                                       -- CTE 1: Reads raw VARIANT JSON packets via _sources.yml
    SELECT
        RAW_PAYLOAD,                                             -- Entire nested ICU JSON packet stored as VARIANT
        SOURCE_FILE_NAME,                                        -- Audit column: exact Azure JSON filename
        FILE_ROW_NUMBER,                                         -- Audit column: object position inside the JSON file
        INGESTION_TIMESTAMP                                      -- Audit column: Snowpipe load timestamp
    FROM {{ source('molina_telemetry_bronze', 'raw_telemetry_events') }} -- Resolves to MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS
),

flattened_vitals AS (                                            -- CTE 2: Extracts top-level JSON keys & explodes telemetry_readings array
    SELECT
        TRIM(RAW_PAYLOAD:event_id::VARCHAR)           AS event_id,               -- Unique ID for the monitor packet (case-sensitive JSON key)
        TRIM(RAW_PAYLOAD:patient_id::VARCHAR)         AS patient_id,             -- Patient foreign key (joins to EHR stg_patients later!)
        TRIM(RAW_PAYLOAD:device_id::VARCHAR)          AS device_id,              -- Bedside monitor hardware ID (e.g., ICU-MON-101)
        UPPER(TRIM(RAW_PAYLOAD:hospital_unit::VARCHAR)) AS hospital_unit,        -- Standardized ICU wing name (e.g., ICU_EAST)
        UPPER(TRIM(RAW_PAYLOAD:bed_number::VARCHAR))  AS bed_number,             -- Standardized bed identifier (e.g., BED-04)
        RAW_PAYLOAD:recorded_at::TIMESTAMP_NTZ        AS recorded_at,            -- Exact timestamp when monitor captured the vitals
        RAW_PAYLOAD:firmware_version::VARCHAR         AS firmware_version,       -- Schema-drift field (NULL on old packets, populated on new ones)
        RAW_PAYLOAD:sensor_battery_pct::NUMBER(5, 0)  AS sensor_battery_pct,     -- Schema-drift field (NULL on old packets, populated on new ones)
        LOWER(TRIM(f.VALUE:metric::VARCHAR))          AS vital_metric,           -- Flattened vital name (heart_rate_bpm, spo2_pct, systolic_bp)
        f.VALUE:value::FLOAT                          AS vital_value,            -- Flattened numeric vital reading
        UPPER(TRIM(f.VALUE:status::VARCHAR))          AS sensor_reported_status, -- Raw status label sent by sensor (kept for audit—never blindly trusted!)
        CASE                                                                     -- Hospital-verified clinical rule (overrides buggy sensor firmware!)
            WHEN LOWER(TRIM(f.VALUE:metric::VARCHAR)) = 'spo2_pct'
                 AND f.VALUE:value::FLOAT < 88        THEN TRUE
            WHEN LOWER(TRIM(f.VALUE:metric::VARCHAR)) = 'heart_rate_bpm'
                 AND f.VALUE:value::FLOAT > 140       THEN TRUE
            ELSE FALSE
        END                                           AS is_critical_reading,    -- Trusted boolean flag for Gold hourly KPIs
        SOURCE_FILE_NAME                              AS source_file_name,       -- Preserves ADLS JSON file lineage
        FILE_ROW_NUMBER                               AS file_row_number,        -- Preserves JSON row lineage
        INGESTION_TIMESTAMP                           AS ingestion_timestamp     -- Preserves Bronze Snowpipe load timestamp
    FROM source_telemetry,
         LATERAL FLATTEN(INPUT => RAW_PAYLOAD:telemetry_readings) f              -- Explodes 1 JSON packet into 1 row per vital reading
    WHERE RAW_PAYLOAD:event_id IS NOT NULL                                       -- Drops any malformed empty JSON packets defensively
      AND f.VALUE:metric IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (                                                  -- Deduplicates at (event_id + vital_metric) grain
        PARTITION BY TRIM(RAW_PAYLOAD:event_id::VARCHAR),
                     LOWER(TRIM(f.VALUE:metric::VARCHAR))
        ORDER BY INGESTION_TIMESTAMP DESC                                        -- Keeps newest Snowpipe load if a file is ever replayed
    ) = 1
)

SELECT * FROM flattened_vitals                                                   -- Final output built as a VIEW in MOLINA_REFINED_DB.CLINICAL
