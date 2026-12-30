USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA TELEMETRY;

-- Unpack our 2 nested JSON rows into 6 clean tabular vital rows (read-only check)

SELECT
    RAW_PAYLOAD:event_id::VARCHAR          AS EVENT_ID,
    RAW_PAYLOAD:patient_id::VARCHAR        AS PATIENT_ID,
    RAW_PAYLOAD:device_id::VARCHAR         AS DEVICE_ID,
    RAW_PAYLOAD:hospital_unit::VARCHAR     AS HOSPITAL_UNIT,
    RAW_PAYLOAD:bed_number::VARCHAR        AS BED_NUMBER,
    RAW_PAYLOAD:recorded_at::TIMESTAMP_NTZ AS RECORDED_AT,
    f.VALUE:metric::VARCHAR                AS VITAL_METRIC,
    f.VALUE:value::FLOAT                   AS VITAL_VALUE,
    f.VALUE:status::VARCHAR                AS VITAL_STATUS
FROM MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS,
     LATERAL FLATTEN(INPUT => RAW_PAYLOAD:telemetry_readings) f;