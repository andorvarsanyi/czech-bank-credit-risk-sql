"""Shared helpers: database connection and running .sql files."""
from __future__ import annotations

import os
from pathlib import Path

import pandas as pd
import psycopg

ROOT = Path(__file__).resolve().parents[1]
SQL_DIR = ROOT / "sql"
RAW_DIR = ROOT / "data" / "raw"
TABLES = ROOT / "reports" / "tables"
FIGURES = ROOT / "reports" / "figures"

# Override with e.g.  export DATABASE_URL=postgresql://user:pw@host:5432/bank
DATABASE_URL = os.environ.get("DATABASE_URL", "postgresql://postgres:postgres@localhost:5432/bank")


def connect() -> psycopg.Connection:
    return psycopg.connect(DATABASE_URL, autocommit=True)


def run_sql_file(conn: psycopg.Connection, path: Path) -> None:
    """Execute a whole .sql file (several statements) in one round trip."""
    conn.execute(path.read_text(encoding="utf-8"))


def query_df(conn: psycopg.Connection, sql: str) -> pd.DataFrame:
    with conn.cursor() as cur:
        cur.execute(sql)
        # a file may start with SET search_path; move on to the result that returns rows
        while cur.description is None and cur.nextset():
            pass
        cols = [c.name for c in cur.description]
        df = pd.DataFrame(cur.fetchall(), columns=cols)
    # NUMERIC arrives as Decimal; convert to float for analysis/plotting
    for c in df.columns:
        non_null = df[c].dropna()
        if len(non_null) and type(non_null.iloc[0]).__name__ == "Decimal":
            df[c] = df[c].astype(float)
    return df
