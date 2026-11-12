"""Build the SQLite database from the raw CSV.

    python src/build_db.py

Steps
  1. Create the schema (sql/01_schema.sql)
  2. Bulk-load data/raw/heart_data.csv into staging_heart, with empty fields stored as NULL
  3. Populate the normalized tables (sql/02_load.sql)
  4. Create the clean analytical views (sql/04_views.sql)
  5. Run integrity checks and print a short summary
"""

from __future__ import annotations

import csv
import sqlite3
import sys
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[1]
RAW_CSV = PROJECT_ROOT / "data" / "raw" / "heart_data.csv"
DB_PATH = PROJECT_ROOT / "data" / "heart.db"
SQL_DIR = PROJECT_ROOT / "sql"

STAGING_COLUMNS = [
    "patient_id", "age", "sex", "chest_pain_type", "serum_cholestoral",
    "fasting_blood_sugar", "thal", "resting_blood_pressure",
    "resting_electrocardiographic_results", "maximum_heartrate_achieved",
    "exercise_induced_angina", "oldpeak", "slope_of_the_peak_exercise_st_segment",
    "number_of_major_vessels_colored_by_flourosopy", "real_data", "heart_attack",
]


def run_sql_file(conn: sqlite3.Connection, filename: str) -> None:
    conn.executescript((SQL_DIR / filename).read_text())


def load_staging(conn: sqlite3.Connection, csv_path: Path) -> int:
    with csv_path.open(newline="") as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != STAGING_COLUMNS:
            raise ValueError(f"Unexpected CSV header: {reader.fieldnames}")
        rows = [
            tuple(None if row[col] == "" else row[col] for col in STAGING_COLUMNS)
            for row in reader
        ]
    placeholders = ", ".join("?" for _ in STAGING_COLUMNS)
    conn.executemany(
        f"INSERT INTO staging_heart ({', '.join(STAGING_COLUMNS)}) VALUES ({placeholders})",
        rows,
    )
    return len(rows)


def build(db_path: Path = DB_PATH, csv_path: Path = RAW_CSV) -> None:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    db_path.unlink(missing_ok=True)

    conn = sqlite3.connect(db_path)
    try:
        conn.execute("PRAGMA foreign_keys = ON")
        run_sql_file(conn, "01_schema.sql")
        n_staged = load_staging(conn, csv_path)
        run_sql_file(conn, "02_load.sql")
        run_sql_file(conn, "04_views.sql")
        conn.commit()

        fk_violations = conn.execute("PRAGMA foreign_key_check").fetchall()
        if fk_violations:
            raise RuntimeError(f"Foreign-key violations: {fk_violations}")

        counts = {
            t: conn.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0]
            for t in ("patients", "resting_exams", "stress_tests", "imaging",
                      "v_patient_features")
        }
    finally:
        conn.close()

    shown = db_path.relative_to(PROJECT_ROOT) if db_path.is_relative_to(PROJECT_ROOT) else db_path
    print(f"Built {shown}")
    print(f"  staged rows          {n_staged}")
    for table, n in counts.items():
        print(f"  {table:<20} {n}")


if __name__ == "__main__":
    build()
    sys.exit(0)
