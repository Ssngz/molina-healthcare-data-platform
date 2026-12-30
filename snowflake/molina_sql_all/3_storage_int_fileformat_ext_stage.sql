-- Only ACCOUNTADMIN is allowed to build a cloud storage connection
USE ROLE ACCOUNTADMIN;
---An account-level Storage Integration object (MOLINA_AZURE_STORAGE_INT) that creates a passwordless trust relationship between your Snowflake account and Microsoft Entra ID (Azure AD) for stmolinaehrdev01.
CREATE OR REPLACE STORAGE INTEGRATION MOLINA_AZURE_STORAGE_INT
    TYPE = EXTERNAL_STAGE
    STORAGE_PROVIDER = 'AZURE'
    ENABLED = TRUE
    AZURE_TENANT_ID = 'f722fdf9-15d9-44a1-b7cc-9b50957b91d9'
    STORAGE_ALLOWED_LOCATIONS = (
        'azure://stmolinaehrdev01.blob.core.windows.net/raw-ehr/',
        'azure://stmolinaehrdev01.blob.core.windows.net/raw-telemetry/'  ---Even though stmolinaehrdev01 is ADLS Gen2 (and ADF uses .dfs.core.windows.net), Snowflake strictly requires azure:// and .blob.core.windows.net.
    );

    DESC STORAGE INTEGRATION MOLINA_AZURE_STORAGE_INT

-- Let our daily Data Engineer role use this badge (for Stages in Build #4)
GRANT USAGE ON INTEGRATION MOLINA_AZURE_STORAGE_INT TO ROLE MOLINA_DE_FR;

-- Print the handshake link and Snowflake's Azure App Name
DESC INTEGRATION MOLINA_AZURE_STORAGE_INT;

use role MOLINA_DE_FR
show integrations
----------------------------------------------


-- Wear your daily Data Engineer hat (no ACCOUNTADMIN needed!)
USE ROLE MOLINA_DE_FR;
USE DATABASE MOLINA_RAW_DB;

-- =====================================================================
-- 1. EHR SIDE: Parquet Reading Rules + Folder Shortcut (raw-ehr)
-- =====================================================================
USE SCHEMA EHR;

-- File Format: tells Snowflake how to read ADF's Parquet files
CREATE OR REPLACE FILE FORMAT FF_PARQUET_EHR
    TYPE = PARQUET
    COMPRESSION = AUTO
    COMMENT = 'Reading rules for EHR Parquet files landed by ADF';

-- External Stage: bundles your Azure ID badge + folder address + reading rules
CREATE OR REPLACE STAGE STG_ADLS_RAW_EHR
    STORAGE_INTEGRATION = MOLINA_AZURE_STORAGE_INT
    URL = 'azure://stmolinaehrdev01.blob.core.windows.net/raw-ehr/'
    FILE_FORMAT = FF_PARQUET_EHR
    COMMENT = 'Folder shortcut to ADLS Gen2 raw-ehr container';

-- =====================================================================
-- 2. ICU SIDE: JSON Reading Rules + Folder Shortcut (raw-telemetry)
-- =====================================================================
USE SCHEMA TELEMETRY;

-- File Format: tells Snowflake how to read ICU JSON files
-- STRIP_OUTER_ARRAY = TRUE splits a JSON list [...] into separate rows automatically
CREATE OR REPLACE FILE FORMAT FF_JSON_TELEMETRY
    TYPE = JSON
    STRIP_OUTER_ARRAY = TRUE  --Snowflake removes the outer array structure during loading and treats each element as a separate record.the outer square brackets ([]) represent one JSON array.
    IGNORE_UTF8_ERRORS = TRUE  ----healthcare project, FALSE is often the safer choice for critical patient information because you don't want corrupted names or clinical notes to be silently changed
    COMMENT = 'Reading rules for ICU bedside telemetry JSON files';

-- External Stage: shortcut to the ICU telemetry folder
CREATE OR REPLACE STAGE STG_ADLS_RAW_TELEMETRY
    STORAGE_INTEGRATION = MOLINA_AZURE_STORAGE_INT
    URL = 'azure://stmolinaehrdev01.blob.core.windows.net/raw-telemetry/'
    FILE_FORMAT = FF_JSON_TELEMETRY
    COMMENT = 'Folder shortcut to ADLS Gen2 raw-telemetry container';


list @molina_raw_db.ehr.STG_ADLS_RAW_EHR
LIST @MOLINA_RAW_DB.TELEMETRY.STG_ADLS_RAW_TELEMETRY;