"""Tests for the database build and the data-quality findings.

Run with:  pytest -q
Each test builds a fresh database in a temp directory, so tests never touch data/heart.db.
"""

import sqlite3
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from build_db import build  # noqa: E402
from sql_utils import load_named_queries, parse_named_queries, query  # noqa: E402


@pytest.fixture(scope="module")
def conn(tmp_path_factory):
    db_path = tmp_path_factory.mktemp("db") / "heart.db"
    build(db_path=db_path)
    c = sqlite3.connect(db_path)
    yield c
    c.close()


def scalar(conn, sql):
    return conn.execute(sql).fetchone()[0]


# --- query loader -------------------------------------------------------------

def test_parse_named_queries_splits_blocks():
    text = "-- preamble\n-- name: a\nSELECT 1;\n\n-- name: b\nSELECT 2;\n"
    assert parse_named_queries(text) == {"a": "SELECT 1;", "b": "SELECT 2;"}


def test_every_named_query_runs(conn):
    for name in load_named_queries():
        df = query(name, conn)
        assert len(df) > 0, f"{name} returned no rows"


# --- load integrity ---------------------------------------------------------------

def test_all_raw_rows_loaded(conn):
    assert scalar(conn, "SELECT COUNT(*) FROM staging_heart") == 353
    assert scalar(conn, "SELECT COUNT(*) FROM patients") == 353


def test_no_foreign_key_violations(conn):
    assert conn.execute("PRAGMA foreign_key_check").fetchall() == []


# --- data-quality findings ----------------------------------------------------------

def test_fabricated_records_are_the_odd_ids_after_302(conn):
    ids = [r[0] for r in conn.execute(
        "SELECT patient_id FROM patients WHERE patient_id NOT IN (SELECT patient_id FROM stress_tests)")]
    assert len(ids) == 50
    assert ids == list(range(303, 402, 2))


def test_clean_view_excludes_fabricated_and_duplicate_rows(conn):
    assert scalar(conn, "SELECT COUNT(*) FROM v_patient_features") == 302
    assert scalar(conn, "SELECT MAX(patient_id) FROM v_patient_features") == 302
    assert scalar(conn, "SELECT COUNT(*) FROM v_patient_features WHERE patient_id = 164") == 0


def test_invalid_codes_are_nulled(conn):
    assert scalar(conn, "SELECT COUNT(*) FROM v_patient_features WHERE vessels_colored = 4") == 0
    assert scalar(conn, "SELECT COUNT(*) FROM v_patient_features WHERE thal_code = 0") == 0


def test_label_is_inverted_relative_to_raw(conn):
    assert scalar(conn, "SELECT COUNT(*) FROM v_patient_features "
                        "WHERE has_heart_disease <> 1 - label_raw") == 0
    # Clinical sanity check: exercise angina must go with MORE disease in the clean label
    with_angina, without = conn.execute(
        "SELECT AVG(CASE WHEN exercise_angina = 1 THEN has_heart_disease END), "
        "       AVG(CASE WHEN exercise_angina = 0 THEN has_heart_disease END) "
        "FROM v_patient_features").fetchone()
    assert with_angina > without


def test_code_reconciliation_within_one_patient(conn):
    df = query("dq_code_reconciliation", conn)
    assert df["difference"].abs().max() <= 1


# --- risk score -------------------------------------------------------------------

def test_risk_score_range_and_monotonic_prevalence(conn):
    table = query("a_risk_score_table", conn)
    assert table.risk_score.min() == 0 and table.risk_score.max() == 6
    assert table.pct_with_disease.is_monotonic_increasing
    assert table.n_patients.sum() == 302
