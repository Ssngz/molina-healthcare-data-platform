-- Using Snowflake's built-in builder role for now (we'll build custom roles after Watch #2)
USE ROLE SYSADMIN;

-- =====================================================================
-- 1. COMPUTE LAYER: 3 Dedicated Virtual Warehouses
-- =====================================================================
CREATE WAREHOUSE IF NOT EXISTS MOLINA_INGEST_WH
    WITH WAREHOUSE_SIZE = 'X-SMALL'
    AUTO_SUSPEND = 60  ---if the warehouse is inactive for 60 seconds, Snowflake automatically suspends it.
    AUTO_RESUME = TRUE  --If the warehouse is suspended and you execute a query that needs it, Snowflake automatically starts the warehouse again.
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Lightweight compute for staging & ingestion verification';

CREATE WAREHOUSE IF NOT EXISTS MOLINA_TRANSFORM_WH
    WITH WAREHOUSE_SIZE = 'SMALL'
    AUTO_SUSPEND = 120
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Dedicated compute for dbt Core Silver/Gold transformations';

CREATE WAREHOUSE IF NOT EXISTS MOLINA_BI_WH
    WITH WAREHOUSE_SIZE = 'X-SMALL'
    AUTO_SUSPEND = 300
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Dedicated compute for clinical & financial dashboards';

-- =====================================================================
-- 2. STORAGE LAYER: 3 Empty Medallion Databases & Schemas
-- =====================================================================
-- Bronze: raw untouched landing data
CREATE DATABASE IF NOT EXISTS MOLINA_RAW_DB;
CREATE SCHEMA IF NOT EXISTS MOLINA_RAW_DB.EHR;
CREATE SCHEMA IF NOT EXISTS MOLINA_RAW_DB.TELEMETRY;

-- Silver: cleaned/flattened data + real-time ICU alerts
CREATE DATABASE IF NOT EXISTS MOLINA_REFINED_DB;
CREATE SCHEMA IF NOT EXISTS MOLINA_REFINED_DB.CLINICAL;
CREATE SCHEMA IF NOT EXISTS MOLINA_REFINED_DB.ALERTS;

-- Gold: final analytics marts + HIPAA masking policies
CREATE DATABASE IF NOT EXISTS MOLINA_ANALYTICS_DB;
CREATE SCHEMA IF NOT EXISTS MOLINA_ANALYTICS_DB.MARTS;
CREATE SCHEMA IF NOT EXISTS MOLINA_ANALYTICS_DB.GOVERNANCE;

SHOW WAREHOUSES LIKE 'MOLINA_%';
SHOW DATABASES LIKE 'MOLINA_%';
SHOW SCHEMAS IN DATABASE MOLINA_RAW_DB;