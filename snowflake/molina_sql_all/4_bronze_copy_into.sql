
"""ADLS Gen2 (stmolinaehrdev01/raw-ehr/)
  ├── /patients/YYYY/MM/DD/*.parquet   ──┐
  ├── /encounters/YYYY/MM/DD/*.parquet ──┼──► @STG_ADLS_RAW_EHR + FF_PARQUET_EHR
  └── /claims/YYYY/MM/DD/*.parquet     ──┘         │
                                                   ▼  COPY INTO (MOLINA_INGEST_WH)
                                          MOLINA_RAW_DB.EHR (Bronze — Immutable)
                                            ├── RAW_PATIENTS   (7 rows from 3 files)
                                            ├── RAW_ENCOUNTERS (5 rows)
                                            └── RAW_CLAIMS     (5 rows)"""


USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA EHR;

-- Ensures Parquet dates & timestamps from ADF load cleanly
ALTER FILE FORMAT FF_PARQUET_EHR SET USE_LOGICAL_TYPE = TRUE;  --It helps Snowflake understand what the data actually represents, not just how it is physically stored.

-- Create 1 empty Bronze table for Patients (exact MolinaEHR columns + 3 audit columns)
CREATE OR REPLACE TABLE RAW_PATIENTS (
    PATIENT_ID          VARCHAR(20),
    SSN                 VARCHAR(11),
    FIRST_NAME          VARCHAR(50),
    LAST_NAME           VARCHAR(50),
    DATE_OF_BIRTH       DATE,
    GENDER              VARCHAR(10),
    INSURANCE_PLAN      VARCHAR(50),
    PCP_NAME            VARCHAR(100),
    CITY                VARCHAR(50),
    STATE_CODE          VARCHAR(2),
    UPDATED_AT          TIMESTAMP_NTZ,--👉 When was the patient's information last updated in the source system?
    SOURCE_FILE_NAME    VARCHAR(500),  ----
    FILE_ROW_NUMBER     NUMBER,  ----👉 Which row inside the Parquet file contained the patient record?
    INGESTION_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- 1. Load your real Azure Parquet file(s) into RAW_PATIENTS
COPY INTO RAW_PATIENTS
FROM @STG_ADLS_RAW_EHR/patients/
FILE_FORMAT = (FORMAT_NAME = FF_PARQUET_EHR)
PATTERN = '.*\.parquet'
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE  -----Match Parquet fields to Snowflake table columns by name, ignoring uppercase/lowercase differences.
INCLUDE_METADATA = (
    SOURCE_FILE_NAME = METADATA$FILENAME,
    FILE_ROW_NUMBER  = METADATA$FILE_ROW_NUMBER
)
ON_ERROR = 'ABORT_STATEMENT';

-- 2. View your freshly loaded hospital rows!
SELECT * FROM RAW_PATIENTS;

USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA EHR;

-- 1. Empty RAW_PATIENTS and clear its 64-day Load History
TRUNCATE TABLE RAW_PATIENTS;

-- 2. Reload all patient Parquet files with all 3 audit columns populated
COPY INTO RAW_PATIENTS
FROM @STG_ADLS_RAW_EHR/patients/
FILE_FORMAT = (FORMAT_NAME = FF_PARQUET_EHR)
PATTERN = '.*\.parquet'
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE   -----Match Parquet fields to Snowflake table columns by name, ignoring uppercase/lowercase differences.
INCLUDE_METADATA = (
    SOURCE_FILE_NAME    = METADATA$FILENAME,
    FILE_ROW_NUMBER     = METADATA$FILE_ROW_NUMBER,
    INGESTION_TIMESTAMP = METADATA$START_SCAN_TIME
)
ON_ERROR = 'ABORT_STATEMENT';

"""Snowflake generates the metadata automatically, but it doesn't automatically save it into your table.

Your INCLUDE_METADATA instruction is what tells Snowflake to store it.

Easy way to remember:

Snowflake → Provides metadata.
INCLUDE_METADATA → Copies metadata into your table.
RAW_PATIENTS → Stores the metadata permanently as ordinary table values."""

"""Interviewer: "You're loading Parquet files into Snowflake using COPY INTO with MATCH_BY_COLUMN_NAME, and your INGESTION_TIMESTAMP column has DEFAULT CURRENT_TIMESTAMP(), yet every loaded row shows NULL. Why, and how do you fix it without creating duplicate rows?"

Your Answer:

"With MATCH_BY_COLUMN_NAME, Snowflake explicitly inserts NULL for any target column absent from the Parquet file, bypassing column DEFAULT constraints. I fix it by mapping INGESTION_TIMESTAMP = METADATA$START_SCAN_TIME inside INCLUDE_METADATA, and to reload the already-ingested files cleanly without duplicates, I TRUNCATE the Bronze table first—which clears both the bad rows and Snowflake's 64-day Load History—before re-running COPY INTO.""""

-- 3. Verify all 7 rows and confirm INGESTION_TIMESTAMP is populated
SELECT
    PATIENT_ID,
    FIRST_NAME,
    UPDATED_AT,
    SOURCE_FILE_NAME,
    FILE_ROW_NUMBER,
    INGESTION_TIMESTAMP
FROM RAW_PATIENTS;


USE ROLE MOLINA_DE_FR;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA EHR;

---Check which files were loaded into RAW_PATIENTS during the last 24 hours, whether they succeeded or failed, and display the latest loads first.

SELECT
    FILE_NAME,
    STATUS,
    ROW_COUNT,
    ROW_PARSED,
    ERROR_COUNT,
    LAST_LOAD_TIME
FROM TABLE(
    INFORMATION_SCHEMA.COPY_HISTORY(
        TABLE_NAME => 'RAW_PATIENTS',
        START_TIME => DATEADD(HOURS, -24, CURRENT_TIMESTAMP())
    )
)
ORDER BY LAST_LOAD_TIME DESC;

USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA EHR;

-- =====================================================================
-- 1. CREATE THE REMAINING 2 BRONZE EHR TABLES
-- =====================================================================
CREATE OR REPLACE TABLE RAW_ENCOUNTERS (
    ENCOUNTER_ID        VARCHAR(20),
    PATIENT_ID          VARCHAR(20),
    ADMISSION_DATE      TIMESTAMP_NTZ,
    DISCHARGE_DATE      TIMESTAMP_NTZ,
    ADMISSION_TYPE      VARCHAR(30),
    PRIMARY_ICD10_CODE  VARCHAR(15),
    DEPARTMENT          VARCHAR(50),
    UPDATED_AT          TIMESTAMP_NTZ,
    SOURCE_FILE_NAME    VARCHAR(500),
    FILE_ROW_NUMBER     NUMBER,
    INGESTION_TIMESTAMP TIMESTAMP_NTZ
);

CREATE OR REPLACE TABLE RAW_CLAIMS (
    CLAIM_ID            VARCHAR(20),
    ENCOUNTER_ID        VARCHAR(20),
    PATIENT_ID          VARCHAR(20),
    SERVICE_DATE        DATE,
    BILLED_AMOUNT       NUMBER(12, 2),
    PAID_AMOUNT         NUMBER(12, 2),
    CLAIM_STATUS        VARCHAR(20),
    UPDATED_AT          TIMESTAMP_NTZ,
    SOURCE_FILE_NAME    VARCHAR(500),
    FILE_ROW_NUMBER     NUMBER,
    INGESTION_TIMESTAMP TIMESTAMP_NTZ
);

-- =====================================================================
-- 2. LOAD PARQUET FILES FROM ADLS GEN2 VIA COPY INTO
-- =====================================================================
COPY INTO RAW_ENCOUNTERS
FROM @STG_ADLS_RAW_EHR/encounters/
FILE_FORMAT = (FORMAT_NAME = FF_PARQUET_EHR)
PATTERN = '.*\.parquet'
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
INCLUDE_METADATA = (
    SOURCE_FILE_NAME    = METADATA$FILENAME,
    FILE_ROW_NUMBER     = METADATA$FILE_ROW_NUMBER,
    INGESTION_TIMESTAMP = METADATA$START_SCAN_TIME
)
ON_ERROR = 'ABORT_STATEMENT';

COPY INTO RAW_CLAIMS
FROM @STG_ADLS_RAW_EHR/claims/
FILE_FORMAT = (FORMAT_NAME = FF_PARQUET_EHR)
PATTERN = '.*\.parquet'
MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
INCLUDE_METADATA = (
    SOURCE_FILE_NAME    = METADATA$FILENAME,
    FILE_ROW_NUMBER     = METADATA$FILE_ROW_NUMBER,
    INGESTION_TIMESTAMP = METADATA$START_SCAN_TIME
)
ON_ERROR = 'ABORT_STATEMENT';


-- 1. Row-count summary across all 3 Bronze EHR tables
SELECT 'RAW_PATIENTS'   AS TABLE_NAME, COUNT(*) AS ROW_COUNT FROM RAW_PATIENTS
UNION ALL
SELECT 'RAW_ENCOUNTERS' AS TABLE_NAME, COUNT(*) AS ROW_COUNT FROM RAW_ENCOUNTERS
UNION ALL
SELECT 'RAW_CLAIMS'     AS TABLE_NAME, COUNT(*) AS ROW_COUNT FROM RAW_CLAIMS;

-- 2. Spot-check the loaded data + audit columns
SELECT * FROM RAW_ENCOUNTERS LIMIT 10;
SELECT * FROM RAW_CLAIMS LIMIT 10;


------------------------------------------------------------------------------------------------------------------
