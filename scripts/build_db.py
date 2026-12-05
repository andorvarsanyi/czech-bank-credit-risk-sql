"""
Build the database from scratch:

    01_staging.sql      raw TEXT tables
    COPY                load the 8 .asc files into staging
    02_core_schema.sql  typed tables with keys and constraints
    03_transform.sql    clean + translate staging -> bank
    04_indexes.sql      indexes for the analytical queries
    05_views.sql        analytical layer (views / materialized views)

    python scripts/build_db.py
"""
from __future__ import annotations

import time

from common import RAW_DIR, SQL_DIR, connect, run_sql_file

# raw file -> staging table
FILES = {
    "district.asc": "staging.district",
    "account.asc": "staging.account",
    "client.asc": "staging.client",
    "disp.asc": "staging.disp",
    "card.asc": "staging.card",
    "loan.asc": "staging.loan",
    "order.asc": 'staging."order"',
    "trans.asc": "staging.trans",
}


def copy_file(conn, filename: str, table: str) -> None:
    sql = f"COPY {table} FROM STDIN WITH (FORMAT csv, DELIMITER ';', HEADER true, QUOTE '\"')"
    with conn.cursor() as cur, cur.copy(sql) as copy, (RAW_DIR / filename).open("rb") as f:
        while chunk := f.read(1 << 20):
            copy.write(chunk)


def main() -> None:
    t0 = time.time()
    with connect() as conn:
        run_sql_file(conn, SQL_DIR / "01_staging.sql")
        for filename, table in FILES.items():
            copy_file(conn, filename, table)
            n = conn.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
            print(f"  loaded {n:>9,} rows -> {table}")
        for step in ("02_core_schema.sql", "03_transform.sql", "04_indexes.sql", "05_views.sql"):
            run_sql_file(conn, SQL_DIR / step)
            print(f"  ran    {step}")
        # VACUUM cannot run inside a multi-statement batch; it refreshes the visibility
        # map so the as-of lookups can use Index Only Scans (docs/query_performance.md)
        conn.execute("VACUUM ANALYZE bank.mv_account_day_balance")
    print(f"Database built in {time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
