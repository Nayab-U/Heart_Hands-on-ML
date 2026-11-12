-- =============================================================================
-- 03_data_quality.sql
-- Data-quality audit. Each block below is a named query. The notebook and
-- tests load them by name, using the `-- name:` marker that starts each block.
-- =============================================================================


-- name: dq_row_counts
-- How many rows reached each table? Gaps between tables point to incomplete records.
SELECT 'staging_heart' AS table_name, COUNT(*) AS n_rows FROM staging_heart
UNION ALL SELECT 'patients',      COUNT(*) FROM patients
UNION ALL SELECT 'resting_exams', COUNT(*) FROM resting_exams
UNION ALL SELECT 'stress_tests',  COUNT(*) FROM stress_tests
UNION ALL SELECT 'imaging',       COUNT(*) FROM imaging;


-- name: dq_null_profile
-- Missing values per raw column, as a count and a share of all rows.
WITH nulls AS (
    SELECT 'age' AS column_name, SUM(age IS NULL) AS n_null FROM staging_heart
    UNION ALL SELECT 'sex',                     SUM(sex IS NULL)                                           FROM staging_heart
    UNION ALL SELECT 'chest_pain_type',         SUM(chest_pain_type IS NULL)                               FROM staging_heart
    UNION ALL SELECT 'serum_cholestoral',       SUM(serum_cholestoral IS NULL)                             FROM staging_heart
    UNION ALL SELECT 'fasting_blood_sugar',     SUM(fasting_blood_sugar IS NULL)                           FROM staging_heart
    UNION ALL SELECT 'thal',                    SUM(thal IS NULL)                                          FROM staging_heart
    UNION ALL SELECT 'resting_blood_pressure',  SUM(resting_blood_pressure IS NULL)                        FROM staging_heart
    UNION ALL SELECT 'resting_ecg',             SUM(resting_electrocardiographic_results IS NULL)          FROM staging_heart
    UNION ALL SELECT 'max_heart_rate',          SUM(maximum_heartrate_achieved IS NULL)                    FROM staging_heart
    UNION ALL SELECT 'exercise_angina',         SUM(exercise_induced_angina IS NULL)                       FROM staging_heart
    UNION ALL SELECT 'oldpeak',                 SUM(oldpeak IS NULL)                                       FROM staging_heart
    UNION ALL SELECT 'st_slope',                SUM(slope_of_the_peak_exercise_st_segment IS NULL)         FROM staging_heart
    UNION ALL SELECT 'vessels_colored',         SUM(number_of_major_vessels_colored_by_flourosopy IS NULL) FROM staging_heart
    UNION ALL SELECT 'real_data',               SUM(real_data IS NULL)                                     FROM staging_heart
    UNION ALL SELECT 'heart_attack',            SUM(heart_attack IS NULL)                                  FROM staging_heart
)
SELECT
    column_name,
    n_null,
    ROUND(100.0 * n_null / (SELECT COUNT(*) FROM staging_heart), 1) AS pct_null
FROM nulls
ORDER BY n_null DESC, column_name;


-- name: dq_incomplete_patients_profile
-- Anti-join: patients with no row in any exam table, profiled against everyone else.
WITH completeness AS (
    SELECT
        p.*,
        CASE WHEN r.patient_id IS NULL AND s.patient_id IS NULL AND i.patient_id IS NULL
             THEN 'no exam data' ELSE 'has exam data' END AS record_status
    FROM patients p
    LEFT JOIN resting_exams r ON r.patient_id = p.patient_id
    LEFT JOIN stress_tests  s ON s.patient_id = p.patient_id
    LEFT JOIN imaging       i ON i.patient_id = p.patient_id
)
SELECT
    record_status,
    COUNT(*)                                        AS n_patients,
    MIN(patient_id)                                 AS min_id,
    MAX(patient_id)                                 AS max_id,
    ROUND(100.0 * AVG(patient_id % 2 = 1), 0)       AS pct_odd_ids,
    MIN(age)                                        AS min_age,
    MAX(age)                                        AS max_age,
    ROUND(100.0 * AVG(age < 30 OR age > 80), 0)     AS pct_age_outside_30_80,
    ROUND(100.0 * AVG(label_raw), 0)                AS pct_label_1
FROM completeness
GROUP BY record_status
ORDER BY record_status DESC;


-- name: dq_id_sequence_gaps
-- Window function: find gaps in the patient_id sequence and where they start.
WITH ordered AS (
    SELECT
        patient_id,
        LAG(patient_id) OVER (ORDER BY patient_id) AS prev_id
    FROM patients
)
SELECT
    CASE WHEN patient_id < 303 THEN 'ids 0-302' ELSE 'ids 303+' END AS id_range,
    COUNT(*)                                       AS n_rows,
    SUM(patient_id - prev_id > 1)                  AS n_gaps,
    MAX(patient_id - prev_id)                      AS largest_step
FROM ordered
WHERE prev_id IS NOT NULL
GROUP BY id_range;


-- name: dq_source_tag_reliability
-- Can the `real_data` tag tell the two groups apart? Cross-tab of tag against completeness.
SELECT
    COALESCE(p.source_tag, '(null)')                         AS source_tag,
    SUM(s.patient_id IS NOT NULL)                            AS has_exam_data,
    SUM(s.patient_id IS NULL)                                AS no_exam_data
FROM patients p
LEFT JOIN stress_tests s ON s.patient_id = p.patient_id
GROUP BY source_tag
ORDER BY source_tag;


-- name: dq_duplicate_records
-- Exact duplicates on every attribute except the id, found with ROW_NUMBER().
WITH ranked AS (
    SELECT
        patient_id, age, sex, chest_pain_type, serum_cholestoral, maximum_heartrate_achieved,
        ROW_NUMBER() OVER (
            PARTITION BY age, sex, chest_pain_type, serum_cholestoral, fasting_blood_sugar, thal,
                         resting_blood_pressure, resting_electrocardiographic_results,
                         maximum_heartrate_achieved, exercise_induced_angina, oldpeak,
                         slope_of_the_peak_exercise_st_segment,
                         number_of_major_vessels_colored_by_flourosopy, heart_attack
            ORDER BY patient_id
        ) AS copy_number
    FROM staging_heart
)
SELECT
    CASE WHEN chest_pain_type IS NULL THEN 'no exam data' ELSE 'has exam data' END AS record_status,
    COUNT(*) AS n_duplicate_copies
FROM ranked
WHERE copy_number > 1
GROUP BY record_status;


-- name: dq_invalid_codes
-- Codes that fall outside the documented domain of the source data.
SELECT 'imaging.thal_code = 0'        AS check_name,
       'UCI thal has 3 valid values; 0 is not one of them' AS rule,
       COUNT(*) AS n_rows
FROM imaging WHERE thal_code = 0
UNION ALL
SELECT 'imaging.vessels_colored = 4',
       'UCI ca is documented as 0-3',
       COUNT(*)
FROM imaging WHERE vessels_colored = 4
UNION ALL
SELECT 'resting_exams.cholesterol > 500',
       'Plausible but extreme; kept, flagged as an outlier',
       COUNT(*)
FROM resting_exams WHERE cholesterol > 500
UNION ALL
SELECT 'stress_tests.max_hr > 220 - age',
       'Above age-predicted maximum; plausible, kept',
       COUNT(*)
FROM stress_tests s JOIN patients p USING (patient_id)
WHERE s.max_hr > 220 - p.age;


-- name: dq_code_reconciliation
-- Match every coded category's frequency against the UCI source documentation.
WITH observed AS (
    SELECT 'chest_pain' AS feature, chest_pain_code AS code, COUNT(*) AS n_observed
    FROM stress_tests GROUP BY chest_pain_code
    UNION ALL
    SELECT 'st_slope', st_slope_code, COUNT(*) FROM stress_tests GROUP BY st_slope_code
    UNION ALL
    SELECT 'thal', thal_code, COUNT(*) FROM imaging GROUP BY thal_code
    UNION ALL
    SELECT 'rest_ecg', rest_ecg_code, COUNT(*) FROM resting_exams GROUP BY rest_ecg_code
),
documented AS (
    SELECT 'chest_pain' AS feature, code, label, uci_code, uci_count, mapping_confidence FROM dim_chest_pain
    UNION ALL SELECT 'st_slope', code, label, uci_code, uci_count, mapping_confidence FROM dim_st_slope
    UNION ALL SELECT 'thal',     code, label, uci_code, uci_count, mapping_confidence FROM dim_thal
    UNION ALL SELECT 'rest_ecg', code, label, uci_code, uci_count, mapping_confidence FROM dim_rest_ecg
)
SELECT
    d.feature,
    d.code,
    d.label,
    d.uci_code,
    o.n_observed,
    d.uci_count,
    o.n_observed - d.uci_count AS difference,
    d.mapping_confidence
FROM documented d
JOIN observed o ON o.feature = d.feature AND o.code = d.code
ORDER BY d.feature, d.code;


-- name: dq_label_reconciliation
-- Which raw label value lines up with "no disease" in the UCI source?
SELECT
    p.label_raw,
    COUNT(*) AS n_observed,
    (SELECT uci_count FROM ref_uci_label WHERE uci_label LIKE 'No disease%') AS uci_no_disease,
    (SELECT uci_count FROM ref_uci_label WHERE uci_label LIKE 'Disease%')    AS uci_disease
FROM patients p
JOIN stress_tests s USING (patient_id)
GROUP BY p.label_raw;


-- name: dq_label_direction
-- Sanity check: rate of label_raw = 1 among patients with and without textbook risk markers.
SELECT 'Exercise-induced angina' AS risk_marker,
       ROUND(100.0 * AVG(CASE WHEN s.exercise_angina = 1 THEN p.label_raw END), 0) AS pct_label_1_with_marker,
       ROUND(100.0 * AVG(CASE WHEN s.exercise_angina = 0 THEN p.label_raw END), 0) AS pct_label_1_without_marker
FROM patients p JOIN stress_tests s USING (patient_id)
UNION ALL
SELECT '1+ blocked vessel on fluoroscopy',
       ROUND(100.0 * AVG(CASE WHEN i.vessels_colored BETWEEN 1 AND 3 THEN p.label_raw END), 0),
       ROUND(100.0 * AVG(CASE WHEN i.vessels_colored = 0 THEN p.label_raw END), 0)
FROM patients p JOIN imaging i USING (patient_id)
UNION ALL
SELECT 'Reversible thallium defect',
       ROUND(100.0 * AVG(CASE WHEN i.thal_code = 3 THEN p.label_raw END), 0),
       ROUND(100.0 * AVG(CASE WHEN i.thal_code = 2 THEN p.label_raw END), 0)
FROM patients p JOIN imaging i USING (patient_id)
UNION ALL
SELECT 'Male sex',
       ROUND(100.0 * AVG(CASE WHEN p.sex = 'M' THEN p.label_raw END), 0),
       ROUND(100.0 * AVG(CASE WHEN p.sex = 'F' THEN p.label_raw END), 0)
FROM patients p JOIN stress_tests s USING (patient_id);
