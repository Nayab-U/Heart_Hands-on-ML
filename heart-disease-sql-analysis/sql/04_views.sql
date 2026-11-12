-- =============================================================================
-- 04_views.sql
-- v_patient_features : one clean, analysis-ready row per genuine patient.
-- v_risk_flags       : six guideline-based binary risk flags + a 0-6 score.
--
-- Cleaning decisions (all supported by 03_data_quality.sql):
--   1. INNER JOINs keep only patients with exam data. This drops the 50
--      fabricated records (odd ids 303-401) that have only age, sex and a label.
--   2. One exact duplicate of a genuine patient (a known defect of the Kaggle
--      copy) is dropped. The lowest patient_id is kept.
--   3. Invalid codes become NULL: thal_code 0 and vessels_colored 4.
--   4. The label is inverted. Raw `heart_attack = 1` matches the UCI
--      "no disease" class, so has_heart_disease = 1 - label_raw.
--   5. Remaining NULLs (age, sex, max_hr) stay NULL. Imputation happens inside
--      the cross-validated ML pipeline, so it can't leak information.
--   6. Derived features: age band, % of age-predicted max heart rate,
--      and decoded category labels from the lookup tables.
-- =============================================================================

DROP VIEW IF EXISTS v_risk_flags;
DROP VIEW IF EXISTS v_patient_features;

CREATE VIEW v_patient_features AS
WITH duplicate_copies AS (
    SELECT patient_id
    FROM (
        SELECT
            patient_id,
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
    WHERE copy_number > 1
)
SELECT
    p.patient_id,
    p.age,
    p.sex,
    CASE
        WHEN p.age IS NULL THEN NULL
        WHEN p.age < 45 THEN '<45'
        WHEN p.age < 55 THEN '45-54'
        WHEN p.age < 65 THEN '55-64'
        ELSE '65+'
    END                                              AS age_band,

    -- resting exam
    r.resting_bp,
    r.cholesterol,
    r.fasting_bs_gt_120,
    r.rest_ecg_code,
    ecg.label                                        AS rest_ecg,

    -- stress test
    s.chest_pain_code,
    cp.label                                         AS chest_pain,
    s.max_hr,
    ROUND(100.0 * s.max_hr / (220 - p.age), 1)       AS pct_age_predicted_max_hr,
    s.exercise_angina,
    s.st_depression,
    s.st_slope_code,
    sl.label                                         AS st_slope,

    -- imaging
    NULLIF(i.vessels_colored, 4)                     AS vessels_colored,
    NULLIF(i.thal_code, 0)                           AS thal_code,
    CASE WHEN i.thal_code = 0 THEN NULL ELSE th.label END AS thal,

    -- outcome
    p.label_raw,
    1 - p.label_raw                                  AS has_heart_disease
FROM patients p
JOIN resting_exams r  ON r.patient_id = p.patient_id
JOIN stress_tests  s  ON s.patient_id = p.patient_id
JOIN imaging       i  ON i.patient_id = p.patient_id
LEFT JOIN dim_rest_ecg   ecg ON ecg.code = r.rest_ecg_code
LEFT JOIN dim_chest_pain cp  ON cp.code  = s.chest_pain_code
LEFT JOIN dim_st_slope   sl  ON sl.code  = s.st_slope_code
LEFT JOIN dim_thal       th  ON th.code  = i.thal_code
WHERE p.patient_id NOT IN (SELECT patient_id FROM duplicate_copies);


-- -----------------------------------------------------------------------------
-- v_risk_flags: a transparent, rule-based risk score.
-- The six flags were chosen up front from standard stress-test and imaging
-- criteria, not tuned on this data. Each flag is 0 or 1 (NULL counts as 0).
-- Note: "asymptomatic" chest pain is a known high-risk group in this cohort.
-- These patients were all referred for angiography, and "asymptomatic" means
-- their presentation was not classic angina, not that they were healthy.
-- -----------------------------------------------------------------------------
CREATE VIEW v_risk_flags AS
WITH flags AS (
    SELECT
        patient_id,
        has_heart_disease,
        CASE WHEN exercise_angina = 1                 THEN 1 ELSE 0 END AS flag_exercise_angina,
        CASE WHEN st_depression >= 2                  THEN 1 ELSE 0 END AS flag_st_depression_2mm,
        CASE WHEN st_slope IN ('Flat', 'Downsloping') THEN 1 ELSE 0 END AS flag_flat_or_down_slope,
        CASE WHEN vessels_colored >= 1                THEN 1 ELSE 0 END AS flag_blocked_vessel,
        CASE WHEN thal = 'Reversible defect'          THEN 1 ELSE 0 END AS flag_reversible_defect,
        CASE WHEN chest_pain = 'Asymptomatic'         THEN 1 ELSE 0 END AS flag_asymptomatic_pain
    FROM v_patient_features
)
SELECT
    *,
    flag_exercise_angina + flag_st_depression_2mm + flag_flat_or_down_slope
      + flag_blocked_vessel + flag_reversible_defect + flag_asymptomatic_pain AS risk_score
FROM flags;
