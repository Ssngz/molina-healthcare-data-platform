"""TRACK 2 — REAL-TIME ICU TELEMETRY (Build #6 + Build #7A)
Azure raw-telemetry/*.json
  ──► Event Grid (evgs-molina-telemetry-snowpipe)       [Motion Sensor]
  ──► Storage Queue (sq-molina-telemetry-snowpipe)      [Mailbox]
  ──► Notification Int (MOLINA_AZURE_QUEUE_INT)         [Mailbox Key]
  ──► Snowpipe (PIPE_RAW_TELEMETRY_EVENTS)              [Serverless Auto-Loader]
  ──► MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS      [Bronze VARIANT Table]
  ──► Append-Only Stream (STRM_RAW_TELEMETRY_EVENTS)    [CDC Bookmark]
  ──► Serverless Task (TSK_ICU_CRITICAL_ALERTS)         [LATERAL FLATTEN + Thresholds]
  ──► MOLINA_REFINED_DB.ALERTS.ICU_VITAL_ALERTS         [Silver Sub-60s Alerts]

TRACK 1 — EHR BATCH AUTOMATION (Build #7B)
TSK_EHR_COPY_PATIENTS (Root — CRON 2:00 AM IST)
  ├──► TSK_EHR_COPY_ENCOUNTERS (Parallel Child)
  └──► TSK_EHR_COPY_CLAIMS     (Parallel Child)"""


USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA TELEMETRY;

CREATE OR REPLACE TABLE RAW_TELEMETRY_EVENTS (
    RAW_PAYLOAD         VARIANT,        -- Stores the full raw ICU JSON packet
    SOURCE_FILE_NAME    VARCHAR(500),   -- Exact Azure JSON filename
    FILE_ROW_NUMBER     NUMBER,         -- Row number inside the JSON file
    INGESTION_TIMESTAMP TIMESTAMP_NTZ   -- Exact timestamp Snowflake loaded the row
);


-- Creating an integration requires ACCOUNTADMIN (just like Build #3)
USE ROLE ACCOUNTADMIN;

-- 1. Create the mailbox connection pointing to your Azure Storage Queue
CREATE OR REPLACE NOTIFICATION INTEGRATION MOLINA_AZURE_QUEUE_INT
    ENABLED = TRUE
    TYPE = QUEUE
    NOTIFICATION_PROVIDER = AZURE_STORAGE_QUEUE
    AZURE_STORAGE_QUEUE_PRIMARY_URI = 'https://stmolinaehrdev01.queue.core.windows.net/sq-molina-telemetry-snowpipe'
    AZURE_TENANT_ID = 'f722fdf9-15d9-44a1-b7cc-9b50957b91d9';

-- 2. Give your daily Data Engineer role permission to use it and create Snowpipes
GRANT USAGE ON INTEGRATION MOLINA_AZURE_QUEUE_INT TO ROLE MOLINA_DE_FR;
GRANT CREATE PIPE ON SCHEMA MOLINA_RAW_DB.TELEMETRY TO ROLE MOLINA_DE_FR;

-- 3. Get the Azure consent link and app name (exact same as Build #3)
DESC NOTIFICATION INTEGRATION MOLINA_AZURE_QUEUE_INT;




-- 1. Create the automatic Snowpipe pointing to your Azure Queue
CREATE OR REPLACE PIPE PIPE_RAW_TELEMETRY_EVENTS
    AUTO_INGEST = TRUE
    INTEGRATION = 'MOLINA_AZURE_QUEUE_INT'
    COMMENT = 'Auto-ingests ICU bedside telemetry JSON files from ADLS Gen2 raw-telemetry/'
AS
COPY INTO MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS (
    RAW_PAYLOAD,
    SOURCE_FILE_NAME,
    FILE_ROW_NUMBER,
    INGESTION_TIMESTAMP
)
FROM (
    SELECT
        $1,
        METADATA$FILENAME,
        METADATA$FILE_ROW_NUMBER,
        METADATA$START_SCAN_TIME
    FROM @MOLINA_RAW_DB.TELEMETRY.STG_ADLS_RAW_TELEMETRY
)
FILE_FORMAT = (FORMAT_NAME = 'MOLINA_RAW_DB.TELEMETRY.FF_JSON_TELEMETRY')
ON_ERROR = 'CONTINUE';

-- 2. Health check: confirm the pipe is RUNNING and connected to Azure
SELECT SYSTEM$PIPE_STATUS('MOLINA_RAW_DB.TELEMETRY.PIPE_RAW_TELEMETRY_EVENTS');
-- Check if Snowpipe automatically loaded your JSON file!
SELECT * FROM MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS;

SELECT SYSTEM$PIPE_STATUS('MOLINA_RAW_DB.TELEMETRY.PIPE_RAW_TELEMETRY_EVENTS

USE ROLE MOLINA_DE_FR;
USE WAREHOUSE MOLINA_INGEST_WH;
USE DATABASE MOLINA_RAW_DB;
USE SCHEMA TELEMETRY;

-- 1. Check the raw file sitting inside your Azure container (External Stage)
LIST @MOLINA_RAW_DB.TELEMETRY.STG_ADLS_RAW_TELEMETRY;

-- 2. Check the Snowpipe health & last event received from Azure Queue
SELECT SYSTEM$PIPE_STATUS('MOLINA_RAW_DB.TELEMETRY.PIPE_RAW_TELEMETRY_EVENTS');

-- 3. Proof of Snowpipe load history (file name, rows parsed, status, load time)
SELECT
    FILE_NAME,
    PIPE_NAME,
    STATUS,
    ROW_COUNT,
    ROW_PARSED,
    FIRST_ERROR_MESSAGE,
    LAST_LOAD_TIME
FROM TABLE(
    INFORMATION_SCHEMA.COPY_HISTORY(
        TABLE_NAME => 'RAW_TELEMETRY_EVENTS',
        START_TIME => DATEADD(DAYS, -14, CURRENT_TIMESTAMP())
    )
)
ORDER BY LAST_LOAD_TIME DESC;

---- 4. Inspect the actual 2 rows Snowpipe landed in Bronze
SELECT *
FROM MOLINA_RAW_DB.TELEMETRY.RAW_TELEMETRY_EVENTS;




--------------------------------

Bronze VARIANT Table: Created RAW_TELEMETRY_EVENTS with RAW_PAYLOAD VARIANT + 3 audit columns (SOURCE_FILE_NAME, FILE_ROW_NUMBER, INGESTION_TIMESTAMP).

Azure Storage Queue ("The Mailbox"): Created sq-molina-telemetry-snowpipe inside stmolinaehrdev01 to hold file-arrival messages.

Azure Event Grid ("The Motion Sensor"): Registered Microsoft.EventGrid and created evgs-molina-telemetry-snowpipe listening only for Blob Created events with strict Subject Filters (Begins With: /blobServices/default/containers/raw-telemetry/blobs/, Ends With: .json) so raw-ehr/ Parquet files and deletes are ignored.

Notification Integration ("The Mailbox Key"): Created MOLINA_AZURE_QUEUE_INT (TYPE = QUEUE) under ACCOUNTADMIN, approved Snowflake's Entra ID app (q6at48snowflakepacint), and assigned Storage Queue Data Contributor in Azure IAM (so Snowflake can read and delete processed queue messages), then granted USAGE to MOLINA_DE_FR.

Snowpipe & Verification (MOLINA_DE_FR): Created PIPE_RAW_TELEMETRY_EVENTS (AUTO_INGEST = TRUE, INTEGRATION = 'MOLINA_AZURE_QUEUE_INT') mapping $1 (the JSON object) + the 3 METADATA$ columns from @STG_ADLS_RAW_TELEMETRY. Verified live with:

SYSTEM$PIPE_STATUS(...) → "executionState":"RUNNING", "pendingFileCount":0.

Uploaded telemetry_test_01.json → 2 rows (PAT-1001, PAT-1002) auto-loaded into Bronze and confirmed in INFORMATION_SCHEMA.COPY_HISTORY(...)



Simple flow:

A new JSON file arrives in Azure Storage.
Azure sends a notification to an Azure Queue.
Snowpipe receives the notification.
Snowpipe reads the JSON file.
Snowpipe inserts the data into a Snowflake table.

