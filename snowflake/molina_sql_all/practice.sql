create or replace file format sng_file_format
FIELD_DELIMITER = ','
TYPE = 'csv'
SKIP_HEADER = 1
ERROR_ON_COLUMN_COUNT_MISMATCH= false
DATE_FORMAT = 'yy-mm-dd'
FIELD_OPTIONALLY_ENCLOSED_BY= '"'



desc file format sng_file_format
create or replace stream stream_demo
on table employee_stream_practice

show streams
create or replace table consumed_data
as 
select * from stream_demo
select * from consumed_data

CREATE OR REPLACE TABLE employee_stream_practice (
    emp_id      INT PRIMARY KEY,
    first_name  VARCHAR(50),
    last_name   VARCHAR(50),
    email       VARCHAR(100),
    department  VARCHAR(50),
    job_title   VARCHAR(50),
    salary      NUMBER(10,2),
    hire_date   DATE,
    city        VARCHAR(50)
);

INSERT INTO employee_stream_practice VALUES (11,  'tridha',   'Sharma', 'amit.sharma@example.com',   'Engineering', 'Data Engineer',    85000.00, '2021-03-15', 'Kolkata');
INSERT INTO employee_stream_practice VALUES (2,  'Priya',  'Das',    'priya.das@example.com',     'Engineering', 'Senior Engineer',  120000.00, '2019-07-01', 'Bengaluru');
INSERT INTO employee_stream_practice VALUES (3,  'Rahul',  'Verma',  'rahul.verma@example.com',   'Analytics',   'Data Analyst',     65000.00, '2022-01-10', 'Delhi');
INSERT INTO employee_stream_practice VALUES (4,  'Sneha',  'Iyer',   'sneha.iyer@example.com',    'HR',          'HR Manager',       90000.00, '2018-11-20', 'Chennai');
INSERT INTO employee_stream_practice VALUES (5,  'Arjun',  'Mehta',  'sankhasubhra',   'Finance',     'Accountant',       60000.00, '2020-05-05', 'Mumbai');
INSERT INTO employee_stream_practice VALUES (6,  'Neha',   'Gupta',  'neha.gupta@example.com',    'Engineering', 'Data Engineer',    88000.00, '2021-09-12', 'Pune');
INSERT INTO employee_stream_practice VALUES (7,  'Sourav', 'Ghosh',  'sourav.ghosh@example.com',  'Analytics',   'BI Developer',     72000.00, '2020-12-01', 'Kolkata');
INSERT INTO employee_stream_practice VALUES (8,  'Kavita', 'Nair',   'kavita.nair@example.com',   'Marketing',   'Marketing Lead',   95000.00, '2017-06-18', 'Hyderabad');
INSERT INTO employee_stream_practice VALUES (9,  'Vikram', 'Singh',  'vikram.singh@example.com',  'Finance',     'Finance Manager', 110000.00, '2016-02-25', 'Delhi');
INSERT INTO employee_stream_practice VALUES (10, 'Anita',  'Roy',    'anita.roy@example.com',     'HR',          'Recruiter',        55000.00, '2023-04-03', 'Kolkata');

SELECT * FROM employee_stream_practice;
delete from employee_stream_practice where emp_id = 3

update employee_stream_practice 
set FIRST_NAME='Kasi' where emp_id =8


-------------------------------------------


tasks


CREATE DATABASE TASK_DEMO_DB;
USE DATABASE TASK_DEMO_DB;
CREATE SCHEMA TASK_DEMO_SCHEMA;
USE SCHEMA TASK_DEMO_SCHEMA;
CREATE TABLE STUDENT (
    ID INT,
    NAME VARCHAR(50),
    CREATED_AT TIMESTAMP_NTZ
);

SELECT * FROM STUDENT;

INSERT INTO STUDENT
VALUES
(1, 'Rahul', CURRENT_TIMESTAMP()),
(2, 'Priya', CURRENT_TIMESTAMP()),
(3, 'Amit', CURRENT_TIMESTAMP());

SHOW WAREHOUSES
;


CREATE OR REPLACE TASK STUDENT_TASK
WAREHOUSE = COMPUTE_WH
SCHEDULE = '1 MINUTES'
AS
INSERT INTO STUDENT
VALUES (
    4,
    'Sneha',
    CURRENT_TIMESTAMP()
);

ALTER TASK STUDENT_TASK RESUME;
ALTER TASK STUDENT_TASK SUSPEND;

SHOW TASKS;

SELECT *
FROM TABLE(
    INFORMATION_SCHEMA.TASK_HISTORY(
        TASK_NAME => 'STUDENT_TASK'
    )
)
ORDER BY SCHEDULED_TIME DESC;

SELECT *
FROM TASK_DEMO_DB.TASK_DEMO_SCHEMA.STUDENT

CREATE OR REPLACE TABLE STUDENT_SOURCE (
    ID INT,
    NAME VARCHAR(50)
);
CREATE OR REPLACE TABLE STUDENT_TARGET (
    ID INT,
    NAME VARCHAR(50)
);


CREATE OR REPLACE STREAM STUDENT_STREAM
ON TABLE STUDENT_SOURCE
APPEND_ONLY = TRUE;

INSERT INTO STUDENT_SOURCE
VALUES
(1, 'Rahul'),
(2, 'Priya'),
(3, 'Amit');

SELECT * FROM STUDENT_STREAM;

CREATE OR REPLACE TASK STUDENT_LOAD_TASK
WAREHOUSE = COMPUTE_WH
SCHEDULE = '1 MINUTE'
WHEN SYSTEM$STREAM_HAS_DATA('STUDENT_STREAM')
AS
INSERT INTO STUDENT_TARGET (ID, NAME)
SELECT ID, NAME
FROM STUDENT_STREAM;

ALTER TASK STUDENT_LOAD_TASK RESUME;

SELECT * FROM STUDENT_TARGET;
-----------------------------------------------
USE DATABASE TASK_DEMO_DB;
USE SCHEMA TASK_DEMO_SCHEMA;

CREATE OR REPLACE TABLE EMP_SOURCE (
    EMP_ID INT,
    EMP_NAME VARCHAR(50),
    SALARY NUMBER(10,2)
);

CREATE OR REPLACE TABLE EMP_TARGET (
    EMP_ID INT,
    EMP_NAME VARCHAR(50),
    SALARY NUMBER(10,2)
);

INSERT INTO EMP_SOURCE VALUES
(101, 'Rahul', 50000),
(102, 'Priya', 60000),
(103, 'Amit', 70000);

CREATE OR REPLACE STREAM EMP_STREAM
ON TABLE EMP_SOURCE;

INSERT INTO EMP_TARGET
SELECT * FROM EMP_SOURCE;

CREATE OR REPLACE TASK EMP_MERGE_TASK
WAREHOUSE = COMPUTE_WH
SCHEDULE = '1 MINUTE'
WHEN SYSTEM$STREAM_HAS_DATA('EMP_STREAM')
AS
MERGE INTO EMP_TARGET T
USING (
    SELECT EMP_ID, EMP_NAME, SALARY
    FROM EMP_STREAM
    WHERE METADATA$ACTION = 'INSERT'
) S
ON T.EMP_ID = S.EMP_ID

WHEN MATCHED THEN
    UPDATE SET
        T.EMP_NAME = S.EMP_NAME,
        T.SALARY = S.SALARY

WHEN NOT MATCHED THEN
    INSERT (EMP_ID, EMP_NAME, SALARY)
    VALUES (S.EMP_ID, S.EMP_NAME, S.SALARY);

    ALTER TASK EMP_MERGE_TASK RESUME;
UPDATE EMP_SOURCE
SET SALARY = 80000
WHERE EMP_ID = 101;

SELECT * FROM EMP_TARGET;

INSERT INTO EMP_SOURCE
VALUES (104, 'Sneha', 90000);




---------------------------------

CREATE OR REPLACE TASK EMP_MERGE_TASK
WAREHOUSE = COMPUTE_WH
SCHEDULE = '5 MINUTES'

WHEN SYSTEM$STREAM_HAS_DATA('EMP_STREAM')

AS

MERGE INTO EMP_TARGET T

USING (
    SELECT
        EMP_ID,
        EMP_NAME,
        SALARY
    FROM EMP_STREAM
    WHERE METADATA$ACTION = 'INSERT'
) S

ON T.EMP_ID = S.EMP_ID

WHEN MATCHED THEN
    UPDATE SET
        T.EMP_NAME = S.EMP_NAME,
        T.SALARY = S.SALARY

WHEN NOT MATCHED THEN
    INSERT (EMP_ID, EMP_NAME, SALARY)
    VALUES (
        S.EMP_ID,
        S.EMP_NAME,
        S.SALARY
    );
------------------------------------------------------------



SELECT CURRENT_USER();

-------------------------------------

json practice

{
  "event_id": "E101",
  "patient_id": "P101",
  "hospital_unit": "ICU",
  "telemetry_readings": [
    {
      "metric": "spo2_pct",
      "value": 85
    },
    {
      "metric": "heart_rate_bpm",
      "value": 145
    }
  ]
}

CREATE OR REPLACE TEMP TABLE HOSPITAL_JSON (
    RAW_PAYLOAD VARIANT
);

INSERT INTO HOSPITAL_JSON
SELECT PARSE_JSON('
{
  "event_id": "E101",
  "patient_id": "P101",
  "hospital_unit": "ICU",
  "telemetry_readings": [
    {
      "metric": "spo2_pct",
      "value": 85
    },
    {
      "metric": "heart_rate_bpm",
      "value": 145
    }
  ]
}
');

PARSE_JSON() converts the JSON text into a Snowflake VARIANT value.

SELECT * FROM HOSPITAL_JSON;

SELECT
    RAW_PAYLOAD:event_id,
    RAW_PAYLOAD:patient_id,
    RAW_PAYLOAD:hospital_unit
FROM HOSPITAL_JSON;

SELECT
    RAW_PAYLOAD:event_id::VARCHAR AS EVENT_ID,
    RAW_PAYLOAD:patient_id::VARCHAR AS PATIENT_ID,
    RAW_PAYLOAD:hospital_unit::VARCHAR AS HOSPITAL_UNIT
FROM HOSPITAL_JSON;


SELECT
    RAW_PAYLOAD:telemetry_readings AS READINGS
FROM HOSPITAL_JSON;

SELECT
    RAW_PAYLOAD:telemetry_readings[0] AS FIRST_READING
FROM HOSPITAL_JSON;


SELECT
    RAW_PAYLOAD:telemetry_readings[0].metric::VARCHAR AS METRIC_1,
    RAW_PAYLOAD:telemetry_readings[0].value::FLOAT AS VALUE_1,
    RAW_PAYLOAD:telemetry_readings[1].metric::VARCHAR AS METRIC_2,
    RAW_PAYLOAD:telemetry_readings[1].value::FLOAT AS VALUE_2
FROM HOSPITAL_JSON;


SELECT
    f.VALUE
FROM HOSPITAL_JSON,
LATERAL FLATTEN(
    INPUT => RAW_PAYLOAD:telemetry_readings
) f;

"For each record in my hospital table, go into the RAW_PAYLOAD JSON, find the telemetry_readings array, convert every array element into a separate row, and name the flattened output f."

Before FLATTEN:
One row contained both objects.
After FLATTEN:
Each object occupies its own row.
That's what FLATTEN does.
It converts array elements into separate rows automatically.


SELECT
    f.VALUE:metric::VARCHAR AS METRIC,
    f.VALUE:value::FLOAT AS VALUE
FROM HOSPITAL_JSON,
LATERAL FLATTEN(
    INPUT => RAW_PAYLOAD:telemetry_readings
) f;

SELECT
    RAW_PAYLOAD:telemetry_readings[0].metric::VARCHAR
FROM HOSPITAL_JSON;

SELECT
    f.VALUE:metric::VARCHAR
FROM HOSPITAL_JSON,
LATERAL FLATTEN(
    INPUT => RAW_PAYLOAD:telemetry_readings
) f;

SELECT
    RAW_PAYLOAD:patient_id::VARCHAR AS PATIENT_ID,
    f.VALUE:metric::VARCHAR AS METRIC
FROM HOSPITAL_JSON,
LATERAL FLATTEN(
    INPUT => RAW_PAYLOAD:telemetry_readings
) f;


---------------------------------------------------------------------------------------------
CREATE OR REPLACE TABLE EMPLOYEES (
    EMP_ID INT,
    EMP_NAME VARCHAR(50),
    DEPT_ID INT,
    SALARY INT,
    CITY VARCHAR(50)
);

INSERT INTO EMPLOYEES
(EMP_ID, EMP_NAME, DEPT_ID, SALARY, CITY)
VALUES
(1, 'Rahul', 101, 50000, 'Kolkata'),
(2, 'Amit', 102, 60000, 'Delhi'),
(3, 'Priya', 103, 75000, 'Mumbai'),
(4, 'Sneha', 101, 55000, 'Kolkata'),
(5, 'Arjun', 104, 80000, 'Bangalore'),
(6, 'Riya', 102, 45000, 'Pune'),
(7, 'Karan', 105, 90000, 'Hyderabad'),
(8, 'Neha', 103, 65000, 'Mumbai'),
(9, 'Sourav', 101, 70000, 'Kolkata'),
(10, 'Pooja', 104, 85000, 'Delhi'),
(11, 'Vikram', 105, 95000, 'Pune'),
(12, 'Anjali', 102, 52000, 'Kolkata'),
(13, 'Rohit', 103, 72000, 'Bangalore'),
(14, 'Megha', 101, 48000, 'Mumbai'),
(15, 'Sanjay', 104, 88000, 'Hyderabad'),
(16, 'Tina', 105, 92000, 'Delhi'),
(17, 'Abhishek', 102, 58000, 'Kolkata'),
(18, 'Simran', 103, 68000, 'Pune'),
(19, 'Deepak', 104, 82000, 'Mumbai'),
(20, 'Nisha', 105, 98000, 'Bangalore');

CREATE OR REPLACE TABLE DEPARTMENTS (
    DEPT_ID INT,
    DEPT_NAME VARCHAR(50),
    LOCATION VARCHAR(50),
    DEPT_BUDGET INT
);

INSERT INTO DEPARTMENTS
(DEPT_ID, DEPT_NAME, LOCATION, DEPT_BUDGET)
VALUES
(101, 'IT', 'Kolkata', 500000),
(102, 'HR', 'Delhi', 300000),
(103, 'Finance', 'Mumbai', 600000),
(104, 'Sales', 'Bangalore', 800000),
(105, 'Marketing', 'Hyderabad', 700000),
(106, 'Operations', 'Pune', 450000),
(107, 'Support', 'Kolkata', 250000),
(108, 'Admin', 'Delhi', 200000),
(109, 'Research', 'Mumbai', 900000),
(110, 'Development', 'Bangalore', 1000000),
(111, 'Quality', 'Hyderabad', 400000),
(112, 'Training', 'Pune', 350000),
(113, 'Security', 'Kolkata', 300000),
(114, 'Logistics', 'Delhi', 550000),
(115, 'Procurement', 'Mumbai', 650000),
(116, 'Legal', 'Bangalore', 450000),
(117, 'Compliance', 'Hyderabad', 500000),
(118, 'Analytics', 'Pune', 750000),
(119, 'Infrastructure', 'Kolkata', 850000),
(120, 'Strategy', 'Delhi', 950000);

WITH CTE_NAME AS (
    SELECT COLUMN_NAME
    FROM TABLE_NAME
    WHERE CONDITION
)
SELECT *
FROM CTE_NAME;

-- STEP 1: Create a CTE containing high-salary employees

WITH HIGH_SALARY_EMP AS (

    SELECT
        EMP_ID,
        EMP_NAME,
        SALARY,
        CITY
    FROM EMPLOYEES
    WHERE SALARY > 60000

)

-- STEP 2: Retrieve records from the CTE

SELECT *
FROM HIGH_SALARY_EMP
ORDER BY SALARY DESC;

-- STEP 1: Join employees with their departments

WITH EMP_DEPT AS (
    SELECT
        E.EMP_ID,
        E.EMP_NAME,
        E.SALARY,
        D.DEPT_NAME,
        D.LOCATION

    FROM EMPLOYEES E

    INNER JOIN DEPARTMENTS D
        ON E.DEPT_ID = D.DEPT_ID
)

-- STEP 2: Retrieve the joined data

SELECT *
FROM EMP_DEPT
ORDER BY EMP_ID;