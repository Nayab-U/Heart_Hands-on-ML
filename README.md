# Heart Disease Risk: A SQL-First Analysis

> A SQL audit of a popular heart-disease dataset found **50 fabricated patient records** and a **target label that is inverted**. After cleaning, a **6-flag risk score written in plain SQL** matches machine-learning models (cross-validated AUC 0.914 vs. 0.918). (visit heart-disease-sql-analysis folder)

![SQL](https://img.shields.io/badge/SQL-SQLite-003B57?logo=sqlite&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.11%2B-3776AB?logo=python&logoColor=white)
![scikit-learn](https://img.shields.io/badge/scikit--learn-ML-F7931E?logo=scikitlearn&logoColor=white)
![Tests](https://img.shields.io/badge/tests-10%20passing-brightgreen)

---

## The question

The data covers 303 patients referred for coronary angiography (the [UCI Cleveland heart-disease study](https://archive.ics.uci.edu/dataset/45/heart+disease)). **Which findings best identify heart disease, and can a transparent rule written in SQL compete with a machine-learning model?**

## What I did

| Step | Tooling | File |
|---|---|---|
| 1. Designed a normalized schema (patients, resting exams, stress tests, imaging, plus lookup tables) | SQL DDL, `CHECK` and `FOREIGN KEY` constraints | [`sql/01_schema.sql`](sql/01_schema.sql) |
| 2. Loaded the raw CSV into staging, then into the normalized tables | Python `csv` + `INSERT … SELECT` | [`src/build_db.py`](src/build_db.py), [`sql/02_load.sql`](sql/02_load.sql) |
| 3. Audited data quality | anti-joins, `LAG`, `ROW_NUMBER`, reconciliation against source docs | [`sql/03_data_quality.sql`](sql/03_data_quality.sql) |
| 4. Built a cleaned analytical view and a rule-based risk score | views, CTEs, `NULLIF`, `CASE` | [`sql/04_views.sql`](sql/04_views.sql) |
| 5. Answered the analysis questions | CTEs, `RANK`, `NTILE`, windowed running totals | [`sql/05_analysis.sql`](sql/05_analysis.sql) |
| 6. Benchmarked the SQL score against ML models | scikit-learn pipelines, repeated stratified CV | [`notebooks/`](notebooks/heart_disease_sql_analysis.ipynb) |
| 7. Locked the findings in with tests | pytest | [`tests/`](tests/test_pipeline.py) |

The SQL lives in `.sql` files, not in Python strings. Each query has a `-- name:` marker, and the notebook loads it by that name ([`src/sql_utils.py`](src/sql_utils.py)).

## Key findings

### 1. 14% of the records are fabricated
Fifty rows have age, sex and a label but **no clinical data at all**. An anti-join against the exam tables isolates them. They use only odd IDs (303, 305, … 401), 34% have ages under 30 or over 80 (vs. 0% of real patients), and their label is close to a coin flip. The dataset's own `real_data` tag can't catch them, because it is also missing on 60 genuine patients.

![Fabricated records](reports/figures/01_fabricated_records.png)

### 2. The target label is upside down
The integer codes in this copy don't follow the UCI numbering. I joined each category's frequency against the published UCI counts, and every code matched to within ±1 patient. The same reconciliation shows that `heart_attack = 1` corresponds to UCI's **no-disease** class (165 vs. 164 patients). The clinical direction agrees: the raw "positive" label is *less* common in patients with exercise angina (23% vs. 70%), blocked vessels (25% vs. 74%) and thallium defects (24% vs. 78%). **A model trained on the raw column would predict health, not disease.**

Clean result: **353 raw rows → 302 genuine, de-duplicated patients**, 7 invalid codes set to NULL, target corrected.

### 3. Stress-test and imaging findings are strong signals; cholesterol is weak

![Risk flags](reports/figures/03_risk_flags.png)

Each of six flags raises prevalence by 39–51 percentage points. Patients with **asymptomatic** chest pain have the *highest* prevalence (73%). This is a selection effect: patients referred for angiography without classic symptoms usually had an abnormal test already. Moving from the lowest to the highest cholesterol quartile adds only 19 points.

![Prevalence by age and sex](reports/figures/02_prevalence_age_sex.png)

### 4. A SQL rule matches machine learning

The six flags add up to a 0–6 score in a single SQL view. Windowed running totals turn the score table into sensitivity and specificity at every cut-off. **Score ≥ 3 gives 80% sensitivity and 92% specificity.**

![Risk score](reports/figures/04_risk_score.png)

| Method | Features | CV AUC (10 × 5-fold) |
|---|---|---|
| Logistic regression | 14 | 0.918 ± 0.034 |
| Random forest | 14 | 0.915 ± 0.034 |
| **SQL risk score** | **6 yes/no flags, no training** | **0.914 ± 0.034** |

![ROC](reports/figures/05_roc_sql_vs_ml.png)

The gap between the methods is about a tenth of the fold-to-fold spread. With 302 patients, clinical knowledge encoded as transparent rules is as good as a fitted model. The rule is also easier to audit, explain and deploy (it is just a database view).

## SQL highlights

```sql
-- Sensitivity and specificity at every score cut-off, using running window sums
SELECT
    risk_score,
    ROUND(100.0 * SUM(n_disease) OVER (ORDER BY risk_score DESC) / SUM(n_disease) OVER (), 1)
        AS sensitivity_if_cutoff_here,
    ROUND(100.0 * (SUM(n_healthy) OVER () - SUM(n_healthy) OVER (ORDER BY risk_score DESC))
        / SUM(n_healthy) OVER (), 1) AS specificity_if_cutoff_here
FROM by_score;
```

```sql
-- Anti-join: patients with no row in any exam table
SELECT p.*
FROM patients p
LEFT JOIN resting_exams r USING (patient_id)
LEFT JOIN stress_tests  s USING (patient_id)
LEFT JOIN imaging       i USING (patient_id)
WHERE r.patient_id IS NULL AND s.patient_id IS NULL AND i.patient_id IS NULL;
```

(The repository versions are fuller; these are trimmed for display.)

## Project structure

```
heart-disease-sql-analysis/
├── data/raw/heart_data.csv        # untouched source file
├── sql/
│   ├── 01_schema.sql              # tables, constraints, lookup tables
│   ├── 02_load.sql                # staging → normalized tables
│   ├── 03_data_quality.sql        # 10 named audit queries
│   ├── 04_views.sql               # v_patient_features, v_risk_flags
│   └── 05_analysis.sql            # 9 named analysis queries
├── src/
│   ├── build_db.py                # builds data/heart.db
│   ├── sql_utils.py               # loads and runs named queries
│   └── plotting.py                # shared chart style
├── notebooks/heart_disease_sql_analysis.ipynb
├── reports/figures/               # charts used in this README
├── tests/test_pipeline.py
├── Makefile
└── requirements.txt
```

## Reproduce

```bash
git clone https://github.com/Nayab-U/Heart_Hands-on-ML.git && cd Heart_Hands-on-ML/heart-disease-sql-analysis
make setup      # create .venv and install requirements
make test       # 10 tests: load integrity + every data-quality finding
make notebook   # rebuild the database, re-run the analysis, regenerate figures
```

The database is plain SQLite (`data/heart.db`). Open it in any SQL client, e.g. `sqlite3 data/heart.db "SELECT * FROM v_risk_flags LIMIT 5"`.

## Limitations

- **Small, selected cohort.** 302 patients from one clinic in the 1980s, all referred for angiography. Prevalence and the "asymptomatic" effect do not carry over to the general population.
- **Code labels were reconstructed** by frequency matching. Chest pain, ST slope and thal match the source almost exactly, but resting-ECG codes 0/1 remain ambiguous and are marked `low` confidence in the lookup table.
- **Risk-flag thresholds** follow clinical convention and weren't tuned on this data, but there is no external validation set.
- This is an analytics portfolio project, not a clinical tool.

## Data source

Detrano, R. et al. (1989). UCI Machine Learning Repository: *Heart Disease* (Cleveland subset). The file used here is a widely circulated re-encoded copy with added synthetic rows.
