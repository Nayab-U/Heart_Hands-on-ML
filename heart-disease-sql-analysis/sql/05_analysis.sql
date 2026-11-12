-- =============================================================================
-- 05_analysis.sql
-- Analysis queries. Everything here runs on the cleaned views from
-- 04_views.sql, so the fabricated records and invalid codes are already
-- excluded.
-- =============================================================================


-- name: a_overview
-- Headline numbers for the cleaned cohort.
SELECT
    COUNT(*)                                       AS n_patients,
    SUM(has_heart_disease)                         AS n_with_disease,
    ROUND(100.0 * AVG(has_heart_disease), 1)       AS pct_with_disease,
    ROUND(AVG(age), 1)                             AS mean_age,
    ROUND(100.0 * AVG(sex = 'M'), 1)               AS pct_male
FROM v_patient_features;


-- name: a_prevalence_by_age_sex
-- Disease prevalence by age band and sex (rows with unknown age or sex excluded).
SELECT
    age_band,
    sex,
    COUNT(*)                                   AS n_patients,
    SUM(has_heart_disease)                     AS n_with_disease,
    ROUND(100.0 * AVG(has_heart_disease), 1)   AS pct_with_disease
FROM v_patient_features
WHERE age_band IS NOT NULL AND sex IS NOT NULL
GROUP BY age_band, sex
ORDER BY CASE age_band WHEN '<45' THEN 1 WHEN '45-54' THEN 2 WHEN '55-64' THEN 3 ELSE 4 END, sex;


-- name: a_chest_pain
-- Prevalence by chest-pain type, with lift over the cohort average (window function).
WITH by_type AS (
    SELECT
        chest_pain,
        COUNT(*)                   AS n_patients,
        AVG(has_heart_disease)     AS rate
    FROM v_patient_features
    GROUP BY chest_pain
)
SELECT
    chest_pain,
    n_patients,
    ROUND(100.0 * rate, 1)                                        AS pct_with_disease,
    ROUND(rate / (SUM(rate * n_patients) OVER () / SUM(n_patients) OVER ()), 2) AS lift_vs_cohort
FROM by_type
ORDER BY rate DESC;


-- name: a_flag_signal
-- How much does each risk flag separate the two outcomes? Ranked with RANK().
WITH long AS (
    SELECT 'Exercise-induced angina'   AS flag, flag_exercise_angina    AS present, has_heart_disease FROM v_risk_flags
    UNION ALL SELECT 'ST depression >= 2 mm',      flag_st_depression_2mm,  has_heart_disease FROM v_risk_flags
    UNION ALL SELECT 'Flat / downsloping ST',      flag_flat_or_down_slope, has_heart_disease FROM v_risk_flags
    UNION ALL SELECT '1+ blocked vessel',          flag_blocked_vessel,     has_heart_disease FROM v_risk_flags
    UNION ALL SELECT 'Reversible thallium defect', flag_reversible_defect,  has_heart_disease FROM v_risk_flags
    UNION ALL SELECT 'Asymptomatic chest pain',    flag_asymptomatic_pain,  has_heart_disease FROM v_risk_flags
),
summary AS (
    SELECT
        flag,
        ROUND(100.0 * AVG(present), 1)                                         AS pct_patients_flagged,
        ROUND(100.0 * AVG(CASE WHEN present = 1 THEN has_heart_disease END), 1) AS pct_disease_if_flagged,
        ROUND(100.0 * AVG(CASE WHEN present = 0 THEN has_heart_disease END), 1) AS pct_disease_if_not
    FROM long
    GROUP BY flag
)
SELECT
    RANK() OVER (ORDER BY pct_disease_if_flagged - pct_disease_if_not DESC) AS signal_rank,
    flag,
    pct_patients_flagged,
    pct_disease_if_flagged,
    pct_disease_if_not,
    ROUND(pct_disease_if_flagged - pct_disease_if_not, 1)                  AS gap_pct_points
FROM summary
ORDER BY signal_rank;


-- name: a_risk_score_table
-- Outcome by risk score, plus sensitivity/specificity at each "score >= k" cut-off (running totals).
WITH by_score AS (
    SELECT
        risk_score,
        COUNT(*)                   AS n_patients,
        SUM(has_heart_disease)     AS n_disease,
        SUM(1 - has_heart_disease) AS n_healthy
    FROM v_risk_flags
    GROUP BY risk_score
),
cumulative AS (
    SELECT
        *,
        SUM(n_disease) OVER (ORDER BY risk_score DESC) AS disease_at_or_above,
        SUM(n_healthy) OVER (ORDER BY risk_score DESC) AS healthy_at_or_above,
        SUM(n_disease) OVER ()                         AS total_disease,
        SUM(n_healthy) OVER ()                         AS total_healthy
    FROM by_score
)
SELECT
    risk_score,
    n_patients,
    n_disease,
    ROUND(100.0 * n_disease / n_patients, 1)                               AS pct_with_disease,
    ROUND(100.0 * disease_at_or_above / total_disease, 1)                  AS sensitivity_if_cutoff_here,
    ROUND(100.0 * (total_healthy - healthy_at_or_above) / total_healthy, 1) AS specificity_if_cutoff_here
FROM cumulative
ORDER BY risk_score;


-- name: a_patient_scores
-- Per-patient score and outcome, used to compute the ROC curve and AUC in Python.
SELECT patient_id, risk_score, has_heart_disease
FROM v_risk_flags
ORDER BY patient_id;


-- name: a_max_hr_by_age_band
-- Does reaching a lower share of the age-predicted max heart rate (220 - age) go with disease?
SELECT
    age_band,
    has_heart_disease,
    COUNT(*)                                   AS n_patients,
    ROUND(AVG(max_hr), 0)                      AS mean_max_hr,
    ROUND(AVG(pct_age_predicted_max_hr), 1)    AS mean_pct_of_predicted
FROM v_patient_features
WHERE age_band IS NOT NULL AND max_hr IS NOT NULL
GROUP BY age_band, has_heart_disease
ORDER BY CASE age_band WHEN '<45' THEN 1 WHEN '45-54' THEN 2 WHEN '55-64' THEN 3 ELSE 4 END,
         has_heart_disease;


-- name: a_cholesterol_quartiles
-- The cholesterol question: does prevalence rise across cholesterol quartiles (NTILE)?
WITH q AS (
    SELECT
        cholesterol,
        has_heart_disease,
        NTILE(4) OVER (ORDER BY cholesterol) AS chol_quartile
    FROM v_patient_features
    WHERE cholesterol IS NOT NULL
)
SELECT
    chol_quartile,
    MIN(cholesterol)                          AS min_chol,
    MAX(cholesterol)                          AS max_chol,
    COUNT(*)                                  AS n_patients,
    ROUND(100.0 * AVG(has_heart_disease), 1)  AS pct_with_disease
FROM q
GROUP BY chol_quartile
ORDER BY chol_quartile;


-- name: a_continuous_by_outcome
-- Mean of each continuous measure by outcome. Computed in SQL, then charted.
SELECT
    CASE has_heart_disease WHEN 1 THEN 'Heart disease' ELSE 'No heart disease' END AS outcome,
    COUNT(*)                          AS n_patients,
    ROUND(AVG(age), 1)                AS mean_age,
    ROUND(AVG(resting_bp), 1)         AS mean_resting_bp,
    ROUND(AVG(cholesterol), 1)        AS mean_cholesterol,
    ROUND(AVG(max_hr), 1)             AS mean_max_hr,
    ROUND(AVG(st_depression), 2)      AS mean_st_depression
FROM v_patient_features
GROUP BY has_heart_disease
ORDER BY has_heart_disease;
