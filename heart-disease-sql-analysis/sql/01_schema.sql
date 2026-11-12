-- =============================================================================
-- 01_schema.sql
-- Database schema for the heart-disease analysis (SQLite dialect).
--
-- Layout
--   staging_heart          raw CSV, loaded as-is (no cleaning, no typing tricks)
--   patients               one row per patient: demographics + recorded label
--   resting_exams          resting vitals & blood work
--   stress_tests           exercise ECG / treadmill results
--   imaging                fluoroscopy + thallium scan results
--   dim_*                  lookup tables that decode the integer category codes
--
-- The split into departments mirrors how this data would live in a hospital
-- system, and makes data-completeness problems visible through joins.
-- =============================================================================

PRAGMA foreign_keys = ON;

DROP VIEW  IF EXISTS v_risk_flags;
DROP VIEW  IF EXISTS v_patient_features;
DROP TABLE IF EXISTS imaging;
DROP TABLE IF EXISTS stress_tests;
DROP TABLE IF EXISTS resting_exams;
DROP TABLE IF EXISTS patients;
DROP TABLE IF EXISTS dim_chest_pain;
DROP TABLE IF EXISTS dim_rest_ecg;
DROP TABLE IF EXISTS dim_st_slope;
DROP TABLE IF EXISTS dim_thal;
DROP TABLE IF EXISTS ref_uci_label;
DROP TABLE IF EXISTS staging_heart;

-- -----------------------------------------------------------------------------
-- Staging: an exact copy of data/raw/heart_data.csv
-- -----------------------------------------------------------------------------
CREATE TABLE staging_heart (
    patient_id                                    INTEGER,
    age                                           REAL,
    sex                                           REAL,
    chest_pain_type                               REAL,
    serum_cholestoral                             REAL,
    fasting_blood_sugar                           REAL,
    thal                                          REAL,
    resting_blood_pressure                        REAL,
    resting_electrocardiographic_results          REAL,
    maximum_heartrate_achieved                    REAL,
    exercise_induced_angina                       REAL,
    oldpeak                                       REAL,
    slope_of_the_peak_exercise_st_segment         REAL,
    number_of_major_vessels_colored_by_flourosopy REAL,
    real_data                                     TEXT,
    heart_attack                                  INTEGER
);

-- -----------------------------------------------------------------------------
-- Lookup tables
-- `uci_code` / `uci_count` come from the original UCI Cleveland documentation
-- (archive.ics.uci.edu/dataset/45/heart+disease, processed.cleveland.data,
-- n = 303). The code-to-label mapping for this copy of the data was found by
-- matching category frequencies to those counts (see 03_data_quality.sql,
-- query dq_code_reconciliation). `mapping_confidence` records how clean that
-- match was.
-- -----------------------------------------------------------------------------
CREATE TABLE dim_chest_pain (
    code               INTEGER PRIMARY KEY,
    label              TEXT NOT NULL,
    uci_code           INTEGER,
    uci_count          INTEGER,
    mapping_confidence TEXT CHECK (mapping_confidence IN ('high', 'low'))
);
INSERT INTO dim_chest_pain VALUES
    (0, 'Asymptomatic',      4, 144, 'high'),
    (1, 'Atypical angina',   2,  50, 'high'),
    (2, 'Non-anginal pain',  3,  86, 'high'),
    (3, 'Typical angina',    1,  23, 'high');

CREATE TABLE dim_rest_ecg (
    code               INTEGER PRIMARY KEY,
    label              TEXT NOT NULL,
    uci_code           INTEGER,
    uci_count          INTEGER,
    mapping_confidence TEXT CHECK (mapping_confidence IN ('high', 'low'))
);
-- Codes 0 and 1 have near-identical frequencies (147 vs 152 here; 148 vs 151
-- in UCI), so their labels cannot be confirmed from counts alone.
INSERT INTO dim_rest_ecg VALUES
    (0, 'Left ventricular hypertrophy', 2, 148, 'low'),
    (1, 'Normal',                       0, 151, 'low'),
    (2, 'ST-T wave abnormality',        1,   4, 'high');

CREATE TABLE dim_st_slope (
    code               INTEGER PRIMARY KEY,
    label              TEXT NOT NULL,
    uci_code           INTEGER,
    uci_count          INTEGER,
    mapping_confidence TEXT CHECK (mapping_confidence IN ('high', 'low'))
);
INSERT INTO dim_st_slope VALUES
    (0, 'Downsloping', 3,  21, 'high'),
    (1, 'Flat',        2, 140, 'high'),
    (2, 'Upsloping',   1, 142, 'high');

CREATE TABLE dim_thal (
    code               INTEGER PRIMARY KEY,
    label              TEXT NOT NULL,
    uci_code           INTEGER,
    uci_count          INTEGER,
    mapping_confidence TEXT CHECK (mapping_confidence IN ('high', 'low'))
);
INSERT INTO dim_thal VALUES
    (0, 'Missing (invalid code)', NULL,   2, 'high'),
    (1, 'Fixed defect',              6,  18, 'high'),
    (2, 'Normal',                    3, 166, 'high'),
    (3, 'Reversible defect',         7, 117, 'high');

-- Reference counts for the outcome in the UCI source.
CREATE TABLE ref_uci_label (
    uci_label TEXT PRIMARY KEY,
    uci_count INTEGER NOT NULL
);
INSERT INTO ref_uci_label VALUES
    ('No disease (num = 0)',      164),
    ('Disease (num = 1..4)',      139);

-- -----------------------------------------------------------------------------
-- Core tables
-- -----------------------------------------------------------------------------
CREATE TABLE patients (
    patient_id   INTEGER PRIMARY KEY,
    age          INTEGER CHECK (age BETWEEN 0 AND 120),
    sex          TEXT    CHECK (sex IN ('F', 'M')),
    source_tag   TEXT,                 -- the raw `real_data` column
    label_raw    INTEGER NOT NULL CHECK (label_raw IN (0, 1))  -- raw `heart_attack`
);

CREATE TABLE resting_exams (
    patient_id          INTEGER PRIMARY KEY REFERENCES patients (patient_id),
    resting_bp          INTEGER,       -- mm Hg on admission
    cholesterol         INTEGER,       -- serum cholesterol, mg/dl
    fasting_bs_gt_120   INTEGER CHECK (fasting_bs_gt_120 IN (0, 1)),
    rest_ecg_code       INTEGER REFERENCES dim_rest_ecg (code)
);

CREATE TABLE stress_tests (
    patient_id          INTEGER PRIMARY KEY REFERENCES patients (patient_id),
    chest_pain_code     INTEGER REFERENCES dim_chest_pain (code),
    max_hr              INTEGER,       -- maximum heart rate achieved, bpm
    exercise_angina     INTEGER CHECK (exercise_angina IN (0, 1)),
    st_depression       REAL,          -- "oldpeak": ST depression vs. rest, mm
    st_slope_code       INTEGER REFERENCES dim_st_slope (code)
);

CREATE TABLE imaging (
    patient_id          INTEGER PRIMARY KEY REFERENCES patients (patient_id),
    vessels_colored     INTEGER,       -- major vessels coloured by fluoroscopy
    thal_code           INTEGER REFERENCES dim_thal (code)
);
