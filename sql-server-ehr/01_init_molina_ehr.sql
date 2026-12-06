-- =========================================================================
-- MOLINA HEALTHCARE: ON-PREMISES EHR & ADF METADATA FRAMEWORK
-- File: sql-server-ehr/01_init_molina_ehr.sql
-- =========================================================================

IF NOT EXISTS (SELECT name FROM sys.databases WHERE name = 'MolinaEHR')
BEGIN
    CREATE DATABASE MolinaEHR;
END
GO

USE MolinaEHR;
GO

-- 1. Create Schemas
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = 'ehr')  EXEC('CREATE SCHEMA ehr');
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = 'meta') EXEC('CREATE SCHEMA meta');
GO

-- =========================================================================
-- 2. OPERATIONAL EHR TABLES (Source System)
-- =========================================================================

-- Patients Table (Contains HIPAA PHI for Snowflake Dynamic Data Masking & SCD-2)
CREATE TABLE ehr.patients (
    patient_id      VARCHAR(20)  PRIMARY KEY,
    ssn             VARCHAR(11)  NOT NULL,
    first_name      VARCHAR(50)  NOT NULL,
    last_name       VARCHAR(50)  NOT NULL,
    date_of_birth   DATE         NOT NULL,
    gender          VARCHAR(10),
    insurance_plan  VARCHAR(50)  NOT NULL,
    pcp_name        VARCHAR(100) NOT NULL,
    city            VARCHAR(50),
    state_code      CHAR(2),
    updated_at      DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);

-- Clinical Encounters Table (Admissions, Discharges, ICD-10 Codes)
CREATE TABLE ehr.encounters (
    encounter_id        VARCHAR(20)  PRIMARY KEY,
    patient_id          VARCHAR(20)  NOT NULL FOREIGN KEY REFERENCES ehr.patients(patient_id),
    admission_date      DATETIME2    NOT NULL,
    discharge_date      DATETIME2    NULL,
    admission_type      VARCHAR(30)  NOT NULL, -- Emergency, Inpatient, Outpatient
    primary_icd10_code  VARCHAR(15)  NOT NULL,
    department          VARCHAR(50)  NOT NULL,
    updated_at          DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);

-- Insurance Claims Table (Used later for 30-day late-arriving claims lookback)
CREATE TABLE ehr.claims (
    claim_id        VARCHAR(20)    PRIMARY KEY,
    encounter_id    VARCHAR(20)    NOT NULL FOREIGN KEY REFERENCES ehr.encounters(encounter_id),
    patient_id      VARCHAR(20)    NOT NULL FOREIGN KEY REFERENCES ehr.patients(patient_id),
    service_date    DATE           NOT NULL,
    billed_amount   DECIMAL(12,2)  NOT NULL,
    paid_amount     DECIMAL(12,2)  NOT NULL,
    claim_status    VARCHAR(20)    NOT NULL, -- Adjudicated, Pending, Denied
    updated_at      DATETIME2      NOT NULL DEFAULT SYSDATETIME()
);
GO

-- =========================================================================
-- 3. ADF METADATA CONTROL & AUDIT TABLES
-- =========================================================================

-- Drives the ADF Lookup -> ForEach -> Parameterized Copy pipeline
CREATE TABLE meta.adf_pipeline_control (
    table_id              INT IDENTITY(1,1) PRIMARY KEY,
    source_schema         VARCHAR(50)  NOT NULL,
    source_table          VARCHAR(100) NOT NULL,
    watermark_column      VARCHAR(50)  NOT NULL,
    last_watermark_value  DATETIME2    NOT NULL,
    target_container      VARCHAR(50)  NOT NULL,
    target_folder         VARCHAR(100) NOT NULL,
    is_active             BIT          NOT NULL DEFAULT 1
);

-- Captures Pipeline RunId, rows copied, and errors on Success/Failure
CREATE TABLE meta.adf_pipeline_audit_log (
    audit_id          INT IDENTITY(1,1) PRIMARY KEY,
    pipeline_run_id   VARCHAR(100)  NOT NULL,
    pipeline_name     VARCHAR(100)  NOT NULL,
    source_table      VARCHAR(100)  NOT NULL,
    rows_copied       INT           NULL,
    status            VARCHAR(20)   NOT NULL, -- Succeeded / Failed
    error_message     NVARCHAR(MAX) NULL,
    logged_at         DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- =========================================================================
-- 4. STORED PROCEDURES CALLED BY ADF
-- =========================================================================

-- Advances the watermark after a successful Copy Activity
CREATE OR ALTER PROCEDURE meta.usp_update_watermark
    @source_table   VARCHAR(100),
    @new_watermark  DATETIME2
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE meta.adf_pipeline_control
    SET last_watermark_value = @new_watermark
    WHERE source_table = @source_table;
END;
GO

-- Writes execution audit records (both Success and Failure branches)
CREATE OR ALTER PROCEDURE meta.usp_log_pipeline_audit
    @pipeline_run_id VARCHAR(100),
    @pipeline_name   VARCHAR(100),
    @source_table    VARCHAR(100),
    @rows_copied     INT = NULL,
    @status          VARCHAR(20),
    @error_message   NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO meta.adf_pipeline_audit_log
        (pipeline_run_id, pipeline_name, source_table, rows_copied, status, error_message)
    VALUES
        (@pipeline_run_id, @pipeline_name, @source_table, @rows_copied, @status, @error_message);
END;
GO

-- =========================================================================
-- 5. SEED INITIAL MOCK DATA & CONTROL METADATA
-- =========================================================================

INSERT INTO ehr.patients
    (patient_id, ssn, first_name, last_name, date_of_birth, gender, insurance_plan, pcp_name, city, state_code, updated_at)
VALUES
    ('PAT-1001', '123-45-6789', 'Elena',   'Rostova',   '1978-04-12', 'Female', 'Molina Medicaid Gold',     'Dr. Sarah Jenkins',  'Columbus',    'OH', '2026-12-01 08:00:00'),
    ('PAT-1002', '234-56-7890', 'Marcus',  'Vance',     '1964-09-23', 'Male',   'Molina Medicare Advantage','Dr. Rajesh Patel',   'Long Beach',  'CA', '2026-12-01 08:15:00'),
    ('PAT-1003', '345-67-8901', 'Priya',   'Nair',      '1989-11-05', 'Female', 'Molina Marketplace Silver','Dr. Sarah Jenkins',  'Houston',     'TX', '2026-12-02 09:30:00'),
    ('PAT-1004', '456-78-9012', 'David',   'Kowalski',  '1952-01-30', 'Male',   'Molina Dual Options',      'Dr. Michael Chen',   'Detroit',     'MI', '2026-12-02 10:45:00'),
    ('PAT-1005', '567-89-0123', 'Sophia',  'Alvarez',   '1995-07-19', 'Female', 'Molina Medicaid Gold',     'Dr. Lisa Brooks',    'Miami',       'FL', '2026-12-03 11:20:00');

INSERT INTO ehr.encounters
    (encounter_id, patient_id, admission_date, discharge_date, admission_type, primary_icd10_code, department, updated_at)
VALUES
    ('ENC-5001', 'PAT-1001', '2026-12-01 09:00:00', '2026-12-03 14:00:00', 'Inpatient',  'J18.9',  'Pulmonology', '2026-12-03 14:05:00'),
    ('ENC-5002', 'PAT-1002', '2026-12-01 22:15:00', '2026-12-05 11:00:00', 'Emergency',  'I50.9',  'ICU',         '2026-12-05 11:10:00'),
    ('ENC-5003', 'PAT-1003', '2026-12-02 10:00:00', '2026-12-02 12:30:00', 'Outpatient', 'E11.9',  'Endocrinology','2026-12-02 12:35:00'),
    ('ENC-5004', 'PAT-1004', '2026-12-03 03:40:00', NULL,                  'Emergency',  'I21.9',  'ICU',         '2026-12-03 04:00:00'),
    ('ENC-5005', 'PAT-1005', '2026-12-04 08:30:00', '2026-12-04 16:00:00', 'Outpatient', 'J45.909','Pulmonology', '2026-12-04 16:15:00');

INSERT INTO ehr.claims
    (claim_id, encounter_id, patient_id, service_date, billed_amount, paid_amount, claim_status, updated_at)
VALUES
    ('CLM-9001', 'ENC-5001', 'PAT-1001', '2026-12-01', 12450.00,  9800.00, 'Adjudicated', '2026-12-04 09:00:00'),
    ('CLM-9002', 'ENC-5002', 'PAT-1002', '2026-12-01', 45200.00, 38900.00, 'Adjudicated', '2026-12-05 15:00:00'),
    ('CLM-9003', 'ENC-5003', 'PAT-1003', '2026-12-02',   850.00,   720.00, 'Adjudicated', '2026-12-03 10:00:00'),
    ('CLM-9004', 'ENC-5004', 'PAT-1004', '2026-12-03', 31000.00,     0.00, 'Pending',     '2026-12-04 12:00:00'),
    ('CLM-9005', 'ENC-5005', 'PAT-1005', '2026-12-04',  1600.00,  1400.00, 'Adjudicated', '2026-12-05 09:30:00');

-- Populate Control Table (Only 'patients' is_active = 1 initially for 1-Table Debug Rule)
INSERT INTO meta.adf_pipeline_control
    (source_schema, source_table, watermark_column, last_watermark_value, target_container, target_folder, is_active)
VALUES
    ('ehr', 'patients',   'updated_at', '1900-01-01 00:00:00', 'raw-ehr', 'patients',   1),
    ('ehr', 'encounters', 'updated_at', '1900-01-01 00:00:00', 'raw-ehr', 'encounters', 0),
    ('ehr', 'claims',     'updated_at', '1900-01-01 00:00:00', 'raw-ehr', 'claims',     0);
GO

-- Quick Verification
SELECT * FROM meta.adf_pipeline_control;
SELECT 'patients' AS tbl, COUNT(*) AS row_cnt FROM ehr.patients
UNION ALL
SELECT 'encounters', COUNT(*) FROM ehr.encounters
UNION ALL
SELECT 'claims', COUNT(*) FROM ehr.claims;