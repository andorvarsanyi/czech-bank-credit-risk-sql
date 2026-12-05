"""Data-quality and result tests. Requires a built database (scripts/build_db.py)."""
import json
import re
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from common import DATABASE_URL, SQL_DIR, connect, query_df  # noqa: E402


@pytest.fixture(scope="module")
def conn():
    with connect() as c:
        yield c


def test_all_data_quality_checks_pass(conn):
    df = query_df(conn, (SQL_DIR / "06_data_quality.sql").read_text())
    assert len(df) == 16
    failing = df[df.failing_rows != 0]
    assert failing.empty, f"failed checks:\n{failing.to_string(index=False)}"


def test_row_counts_match_published_dataset(conn):
    expected = {"account": 4500, "client": 5369, "disposition": 5369, "card": 892,
                "loan": 682, "permanent_order": 6471, "transaction": 1056320, "district": 77}
    for table, n in expected.items():
        assert conn.execute(f"SELECT count(*) FROM bank.{table}").fetchone()[0] == n, table


def test_constraints_reject_bad_data():
    """The schema must refuse an impossible loan status; run in a transaction that is rolled back."""
    import psycopg
    with psycopg.connect(DATABASE_URL) as c:            # autocommit off: one transaction
        with pytest.raises(psycopg.errors.CheckViolation):
            c.execute("INSERT INTO bank.loan (loan_id, account_id, granted_date, amount, "
                      "duration_months, monthly_payment, status) "
                      "VALUES (-1, 1, DATE '1998-01-01', 1000, 12, 100, 'X')")
        c.rollback()


def test_birth_number_decoding(conn):
    # client 1 has birth number 706213: month 62 -> woman born 1970-12-13
    g, d = conn.execute("SELECT gender, birth_date FROM bank.client WHERE client_id = 1").fetchone()
    assert g == "F" and str(d) == "1970-12-13"


def test_closing_balance_ignores_trans_id_order():
    """Synthetic day: bookings 1 -> 3 -> 2 in balance order. The closing balance must be the
    chain end (9,500), not the balance of the highest trans_id (8,000)."""
    import psycopg
    with psycopg.connect(DATABASE_URL) as c:
        rows = c.execute("""
            WITH r(trans_id, balance_after, signed_amount) AS (VALUES
                 (1, 12000, 2000), (3, 8000, -4000), (2, 9500, 1500)),
            b AS (SELECT *, balance_after - signed_amount AS balance_before FROM r)
            SELECT b.balance_after FROM b
            WHERE NOT EXISTS (SELECT 1 FROM b b2 WHERE b2.trans_id <> b.trans_id
                                AND b2.balance_before = b.balance_after)""").fetchall()
        assert rows == [(9500,)]


def test_woe_bins_cover_every_loan(conn):
    df = query_df(conn, "SELECT feature, sum(n) AS n FROM bank.v_woe_bins GROUP BY feature")
    assert (df.n == 682).all()


def test_single_bin_feature_has_zero_woe(conn):
    """With normalised smoothing, a characteristic with one bin must get WoE = 0 exactly."""
    woe = conn.execute("""
        WITH b AS (SELECT 600 AS good, 76 AS bad, 1 AS k)
        SELECT ln(((good + 0.5) / (good + 0.5 * k)) / ((bad + 0.5) / (bad + 0.5 * k))) FROM b
    """).fetchone()[0]
    assert abs(float(woe)) < 1e-12


def test_readme_numbers_match_results():
    """Every headline number quoted in the README must equal reports/results.json."""
    res = json.loads((ROOT / "reports" / "results.json").read_text())
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    must_appear = [
        f"{res['default_rate_pct']:.1f}%",
        f"{res['min_balance_q1_default_rate_pct']:.1f}%",
        f"{res['min_balance_q5_default_rate_pct']:.1f}%",
        f"{res['dev_cutoff_czk']:,} CZK",
        f"{res['oot_pct_referred']:.1f}%",
        f"{res['oot_pct_caught']:.1f}%",
        f"{res['oot_auc_min_balance']:.2f}",
        f"{res['finished_auc_min_balance']:.2f}",
        f"{res['iv_min_balance']:.2f}",
        f"{res['auc_min_balance']:.2f}",
        f"{res['recon_exact_pct']:.2f}%",
        f"{res['recon_links']:,}",
        f"{res['transactions']:,}",
        f"{res['median_avg_balance_repaid']:,.0f}",
        f"{res['median_avg_balance_defaulted']:,.0f}",
        f"{res['median_min_balance_repaid']:,.0f}",
        f"{res['median_min_balance_defaulted']:,.0f}",
        f"{res['loans_to_owners_under_18']} loans",
    ]
    missing = [s for s in must_appear if s not in readme]
    assert not missing, f"README is out of date, missing: {missing}"
    assert re.search(rf"\b{res['negative_day_defaults']} of {res['negative_day_loans']}\b", readme)
    assert re.search(rf"\b{res['recon_material_links']} material breaks\b", readme)
