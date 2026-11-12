-- =============================================================================
-- 02_load.sql
-- Move rows from staging into the normalized tables.
--
-- The load copies values faithfully and does no cleaning. Problems are
-- surfaced by 03_data_quality.sql and handled in 04_clean_view.sql, so every
-- cleaning decision stays visible and reversible.
--
-- A child-table row is only created when the patient has at least one value
-- for that department. A patient with no exam data ends up with no child
-- rows, which is how the data-quality anti-joins find them.
-- =============================================================================

INSERT INTO patients (patient_id, age, sex, source_tag, label_raw)
SELECT
    patient_id,
    CAST(age AS INTEGER),
    CASE sex WHEN 1 THEN 'M' WHEN 0 THEN 'F' END,
    real_data,
    heart_attack
FROM staging_heart;

INSERT INTO resting_exams (patient_id, resting_bp, cholesterol, fasting_bs_gt_120, rest_ecg_code)
SELECT
    patient_id,
    CAST(resting_blood_pressure AS INTEGER),
    CAST(serum_cholestoral AS INTEGER),
    CAST(fasting_blood_sugar AS INTEGER),
    CAST(resting_electrocardiographic_results AS INTEGER)
FROM staging_heart
WHERE COALESCE(resting_blood_pressure, serum_cholestoral, fasting_blood_sugar,
               resting_electrocardiographic_results) IS NOT NULL;

INSERT INTO stress_tests (patient_id, chest_pain_code, max_hr, exercise_angina, st_depression, st_slope_code)
SELECT
    patient_id,
    CAST(chest_pain_type AS INTEGER),
    CAST(maximum_heartrate_achieved AS INTEGER),
    CAST(exercise_induced_angina AS INTEGER),
    oldpeak,
    CAST(slope_of_the_peak_exercise_st_segment AS INTEGER)
FROM staging_heart
WHERE COALESCE(chest_pain_type, maximum_heartrate_achieved, exercise_induced_angina,
               oldpeak, slope_of_the_peak_exercise_st_segment) IS NOT NULL;

INSERT INTO imaging (patient_id, vessels_colored, thal_code)
SELECT
    patient_id,
    CAST(number_of_major_vessels_colored_by_flourosopy AS INTEGER),
    CAST(thal AS INTEGER)
FROM staging_heart
WHERE COALESCE(number_of_major_vessels_colored_by_flourosopy, thal) IS NOT NULL;
