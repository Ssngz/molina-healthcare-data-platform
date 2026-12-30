USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA TELEMETRY;

-- =================================================================
-- QUERY 1: Unpack all nested JSON readings into clean relational rows
-- =================================================================
SELECT
    RAW_PAYLOAD:event_id::VARCHAR           AS EVENT_ID,
    RAW_PAYLOAD:patient_id::VARCHAR         AS PATIENT_ID,
    RAW_PAYLOAD:device_id::VARCHAR          AS DEVICE_ID,
    RAW_PAYLOAD:hospital_unit::VARCHAR      AS HOSPITAL_UNIT,
    RAW_PAYLOAD:bed_number::VARCHAR         AS BED_NUMBER,
    RAW_PAYLOAD:recorded_at::TIMESTAMP_NTZ  AS RECORDED_AT,
    f.VALUE:metric::VARCHAR                 AS VITAL_METRIC,
    f.VALUE:value::FLOAT                    AS VITAL_VALUE,
    f.VALUE:status::VARCHAR                 AS VITAL_STATUS,
    SOURCE_FILE_NAME,
    INGESTION_TIMESTAMP
FROM MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS,
     LATERAL FLATTEN(INPUT => RAW_PAYLOAD:telemetry_readings) f;


-- =================================================================
-- QUERY 2: Preview the exact clinical alert filter (our Task logic!)
-- =================================================================
SELECT
    RAW_PAYLOAD:event_id::VARCHAR           AS EVENT_ID,
    RAW_PAYLOAD:patient_id::VARCHAR         AS PATIENT_ID,
    RAW_PAYLOAD:device_id::VARCHAR          AS DEVICE_ID,
    RAW_PAYLOAD:hospital_unit::VARCHAR      AS HOSPITAL_UNIT,
    RAW_PAYLOAD:bed_number::VARCHAR         AS BED_NUMBER,
    RAW_PAYLOAD:recorded_at::TIMESTAMP_NTZ  AS RECORDED_AT,
    f.VALUE:metric::VARCHAR                 AS VITAL_METRIC,
    f.VALUE:value::FLOAT                    AS VITAL_VALUE,
    CASE
        WHEN f.VALUE:metric::VARCHAR = 'spo2_pct'
             AND f.VALUE:value::FLOAT < 88
             THEN 'CRITICAL_HYPOXIA'
        WHEN f.VALUE:metric::VARCHAR = 'heart_rate_bpm'
             AND f.VALUE:value::FLOAT > 140
             THEN 'CRITICAL_TACHYCARDIA'
    END                                     AS ALERT_TYPE,
    SOURCE_FILE_NAME,
    INGESTION_TIMESTAMP
FROM MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS,
     LATERAL FLATTEN(INPUT => RAW_PAYLOAD:telemetry_readings) f
WHERE (f.VALUE:metric::VARCHAR = 'spo2_pct'
       AND f.VALUE:value::FLOAT < 88)
   OR (f.VALUE:metric::VARCHAR = 'heart_rate_bpm'
       AND f.VALUE:value::FLOAT > 140);


-- =====================================================================
-- STEP 2: Create Silver Real-Time Alert Table (MOLINA_REFINED_DB.ALERTS)
-- =====================================================================

USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_REFINED_DB;
USE SCHEMA ALERTS;

CREATE OR REPLACE TABLE MOLINA_REFINED_DB.ALERTS.ICU_VITAL_ALERTS (
    ALERT_ID             NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    EVENT_ID             VARCHAR(50),
    PATIENT_ID           VARCHAR(20),
    DEVICE_ID            VARCHAR(30),
    HOSPITAL_UNIT        VARCHAR(50),
    BED_NUMBER           VARCHAR(20),
    RECORDED_AT          TIMESTAMP_NTZ,
    VITAL_METRIC         VARCHAR(50),
    VITAL_VALUE          FLOAT,
    ALERT_TYPE           VARCHAR(50),
    ALERT_SEVERITY       VARCHAR(20) DEFAULT 'CRITICAL',
    SOURCE_FILE_NAME     VARCHAR(500),
    BRONZE_INGESTED_AT   TIMESTAMP_NTZ,
    ALERT_CREATED_AT     TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
)
COMMENT = 'Sub-60-second Silver alert table populated by Append-Only Stream and Serverless Task';

-- Confirm the empty table exists
DESC TABLE MOLINA_REFINED_DB.ALERTS.ICU_VITAL_ALERTS;  


-- =====================================================================
-- STEP 3: Create Append-Only Stream (CDC Bookmark on Bronze Telemetry)
-- =====================================================================

USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA TELEMETRY;

-- 1. Create the Append-Only Stream (SHOW_INITIAL_ROWS = TRUE includes existing Bronze rows once)
CREATE OR REPLACE STREAM MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS
    ON TABLE MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS
    APPEND_ONLY = TRUE
    SHOW_INITIAL_ROWS = TRUE
    COMMENT = 'Append-only CDC stream capturing newly ingested ICU JSON telemetry rows';

select * from MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS
-- 2. Check the free Cloud Services stream flag (used by our Serverless Task in Step 4)
SELECT SYSTEM$STREAM_HAS_DATA('MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS') AS HAS_NEW_DATA;

-- 3. Peek inside the Stream to see Snowflake's 3 hidden CDC metadata columns
SELECT
    METADATA$ACTION,
    METADATA$ISUPDATE,
    METADATA$ROW_ID,
    SOURCE_FILE_NAME,
    RAW_PAYLOAD:patient_id::VARCHAR AS PATIENT_ID
FROM MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS;

-- 4. Inspect Stream metadata (check mode = APPEND_ONLY and stale_after timestamp)
SHOW STREAMS LIKE 'STRM_RAW_TELEMETRY_EVENTS' IN SCHEMA MOLINA_RAW_DB.TELEMETRY;


-- =====================================================================
-- STEP 4A (PART 1): One-Time Account Privilege for Serverless Tasks
-- =====================================================================
USE ROLE ACCOUNTADMIN;

GRANT EXECUTE TASK ON ACCOUNT TO ROLE MOLINA_DE_FR;
GRANT EXECUTE MANAGED TASK ON ACCOUNT TO ROLE MOLINA_DE_FR;

-- =====================================================================
-- STEP 4A (PART 2): Create & Resume the Serverless Alert Task
-- =====================================================================
USE ROLE MOLINA_DE_FR;
USE DATABASE MOLINA_REFINED_DB;
USE SCHEMA ALERTS;

CREATE OR REPLACE TASK MOLINA_REFINED_DB.ALERTS.TSK_ICU_CRITICAL_ALERTS
    USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'
    SCHEDULE = '1 MINUTE'
    COMMENT = 'Serverless task detecting critical ICU vitals (SpO2 < 88 or HR > 140) in under 60s'
WHEN
    SYSTEM$STREAM_HAS_DATA('MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS')
AS
INSERT INTO MOLINA_REFINED_DB.ALERTS.ICU_VITAL_ALERTS (
    EVENT_ID,
    PATIENT_ID,
    DEVICE_ID,
    HOSPITAL_UNIT,
    BED_NUMBER,
    RECORDED_AT,
    VITAL_METRIC,
    VITAL_VALUE,
    ALERT_TYPE,
    SOURCE_FILE_NAME,
    BRONZE_INGESTED_AT
)
SELECT
    RAW_PAYLOAD:event_id::VARCHAR           AS EVENT_ID,
    RAW_PAYLOAD:patient_id::VARCHAR         AS PATIENT_ID,
    RAW_PAYLOAD:device_id::VARCHAR          AS DEVICE_ID,
    RAW_PAYLOAD:hospital_unit::VARCHAR      AS HOSPITAL_UNIT,
    RAW_PAYLOAD:bed_number::VARCHAR         AS BED_NUMBER,
    RAW_PAYLOAD:recorded_at::TIMESTAMP_NTZ  AS RECORDED_AT,
    f.VALUE:metric::VARCHAR                 AS VITAL_METRIC,
    f.VALUE:value::FLOAT                    AS VITAL_VALUE,
    CASE
        WHEN f.VALUE:metric::VARCHAR = 'spo2_pct'       AND f.VALUE:value::FLOAT < 88  THEN 'CRITICAL_HYPOXIA'
        WHEN f.VALUE:metric::VARCHAR = 'heart_rate_bpm' AND f.VALUE:value::FLOAT > 140 THEN 'CRITICAL_TACHYCARDIA'
    END                                     AS ALERT_TYPE,
    SOURCE_FILE_NAME,
    INGESTION_TIMESTAMP                     AS BRONZE_INGESTED_AT
FROM MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS,
     LATERAL FLATTEN(INPUT => RAW_PAYLOAD:telemetry_readings) f
WHERE (f.VALUE:metric::VARCHAR = 'spo2_pct'       AND f.VALUE:value::FLOAT < 88)
   OR (f.VALUE:metric::VARCHAR = 'heart_rate_bpm' AND f.VALUE:value::FLOAT > 140);

-- Turn the Task ON (new tasks always start SUSPENDED)
ALTER TASK MOLINA_REFINED_DB.ALERTS.TSK_ICU_CRITICAL_ALERTS RESUME;

-- Verify state = 'started'
SHOW TASKS LIKE 'TSK_ICU_CRITICAL_ALERTS' IN SCHEMA MOLINA_REFINED_DB.ALERTS;


-- =====================================================================
-- STEP 4A (PART 3): Verify Auto-Alert, Stream Reset & Task Run History
-- =====================================================================
USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_REFINED_DB;
USE SCHEMA ALERTS;

-- 1. Check your Silver alert table -> expect 2 critical rows for PAT-1002
SELECT *
FROM MOLINA_REFINED_DB.ALERTS.ICU_VITAL_ALERTS
ORDER BY ALERT_ID;

-- 2. Check the Stream flag -> expect FALSE (bookmark advanced automatically)
SELECT SYSTEM$STREAM_HAS_DATA('MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS') AS HAS_NEW_DATA;

-- 3. Check Task run history -> expect SUCCEEDED on run 1, then SKIPPED on idle runs
SELECT
    NAME,
    STATE,
    SCHEDULED_TIME,
    COMPLETED_TIME,
    ERROR_MESSAGE
FROM TABLE(
    INFORMATION_SCHEMA.TASK_HISTORY(
        TASK_NAME => 'TSK_ICU_CRITICAL_ALERTS',
        SCHEDULED_TIME_RANGE_START => DATEADD(HOUR, -1, CURRENT_TIMESTAMP())
    )
)
ORDER BY SCHEDULED_TIME DESC;



------------------------------------
uploaded new file 


-- =====================================================================
-- STEP 4B: End-to-End Live Verification (Schema Drift + Auto-Alerts)
-- =====================================================================
USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;

-- 1. Prove Schema Drift survived Bronze ingestion cleanly (expect 4 rows total, new keys intact)
SELECT
    SOURCE_FILE_NAME,
    RAW_PAYLOAD:patient_id::VARCHAR       AS PATIENT_ID,
    RAW_PAYLOAD:firmware_version::VARCHAR AS NEW_DRIFT_FIRMWARE,
    RAW_PAYLOAD:sensor_battery_pct::INT   AS NEW_DRIFT_BATTERY,
    INGESTION_TIMESTAMP
FROM MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS
ORDER BY INGESTION_TIMESTAMP DESC;

-- 2. Prove live critical alerts fired automatically + measure end-to-end Bronze->Silver SLA!
SELECT
    ALERT_ID,
    PATIENT_ID,
    HOSPITAL_UNIT,
    BED_NUMBER,
    VITAL_METRIC,
    VITAL_VALUE,
    ALERT_TYPE,
    SOURCE_FILE_NAME,
    DATEDIFF('second', BRONZE_INGESTED_AT, ALERT_CREATED_AT) AS ALERT_LATENCY_SEC
FROM MOLINA_REFINED_DB.ALERTS.ICU_VITAL_ALERTS
ORDER BY ALERT_ID;

-- 3. Confirm Stream reset back to FALSE (zero duplicate alerts)
SELECT SYSTEM$STREAM_HAS_DATA('MOLINA_RAW_DB.TELEMETRY.STRM_RAW_TELEMETRY_EVENTS') AS HAS_NEW_DATA;



MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS   (Bronze — Raw JSON)
        │
        ├──────────────────────────────────────────────────────────┐
        ▼                                                          ▼
MOLINA_REFINED_DB.ALERTS.ICU_VITAL_ALERTS      MOLINA_REFINED_DB.CLINICAL.STG_TELEMETRY_EVENTS
        │                                       (Silver VIEW — Data Engineers only!)
        ▼                                                          │
   [END OF PATH 1]                                                 ▼  (Next in dbt: Gold Mart)
   Read by Tele-ICU alert screen               MOLINA_ANALYTICS_DB.MARTS.FCT_ICU_TELEMETRY_HOURLY
   or nurse push notifications                  (Gold TABLE — Fast, aggregated, HIPAA-governed)
                                                                   │
                                                                   ▼
                                                             [END OF PATH 2]
                                                             Read by Power BI Analyst (MOLINA_ANALYST_FR)
