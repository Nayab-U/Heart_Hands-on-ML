"""Helpers for keeping SQL in .sql files and running it by name.

Queries in sql/03_data_quality.sql and sql/05_analysis.sql are split into blocks.
Each block starts with a marker line:

    -- name: a_overview

`query("a_overview")` returns the result as a pandas DataFrame. This keeps the
SQL readable on GitHub, and stops the notebook from hiding SQL inside Python strings.
"""

from __future__ import annotations

import re
import sqlite3
from functools import lru_cache
from pathlib import Path

import pandas as pd

PROJECT_ROOT = Path(__file__).resolve().parents[1]
SQL_DIR = PROJECT_ROOT / "sql"
DB_PATH = PROJECT_ROOT / "data" / "heart.db"

_NAME_MARKER = re.compile(r"^--\s*name:\s*(\w+)\s*$", re.MULTILINE)


def parse_named_queries(sql_text: str) -> dict[str, str]:
    """Split a SQL file into {name: query_text}, one entry per `-- name:` block."""
    parts = _NAME_MARKER.split(sql_text)
    # parts = [preamble, name1, body1, name2, body2, ...]
    return {name: body.strip() for name, body in zip(parts[1::2], parts[2::2])}


@lru_cache(maxsize=1)
def load_named_queries() -> dict[str, str]:
    """Collect the named queries from every .sql file in sql/."""
    queries: dict[str, str] = {}
    for path in sorted(SQL_DIR.glob("*.sql")):
        for name, body in parse_named_queries(path.read_text()).items():
            if name in queries:
                raise ValueError(f"Duplicate query name {name!r} in {path.name}")
            queries[name] = body
    return queries


def connect(db_path: Path = DB_PATH) -> sqlite3.Connection:
    if not db_path.exists():
        raise FileNotFoundError(f"{db_path} not found. Run `python src/build_db.py` first.")
    conn = sqlite3.connect(db_path)
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def query(name: str, conn: sqlite3.Connection | None = None) -> pd.DataFrame:
    """Run a named query and return the result as a DataFrame."""
    sql = load_named_queries()[name]
    if conn is not None:
        return pd.read_sql_query(sql, conn)
    with connect() as c:
        return pd.read_sql_query(sql, c)


def show_sql(name: str) -> str:
    """Return a named query's SQL text, for display in the notebook."""
    return load_named_queries()[name]
