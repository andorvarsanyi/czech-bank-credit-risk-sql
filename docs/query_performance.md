# Query performance: why one index matters

The behavioural features need each account's **end-of-day balance on each of the 90 days
before the loan was granted**: 682 loans x 90 days = 61,380 "as-of" lookups. Each lookup asks
for the latest booking day on or before a date. It runs against `mv_account_day_balance`
(814,768 account-days, one closing balance per account and booking day; see
[`sql/05_views.sql`](../sql/05_views.sql)):

```sql
SELECT l.loan_id, cal.day, b.closing_balance
FROM loan l
CROSS JOIN LATERAL (SELECT l.granted_date - k AS day FROM generate_series(1, 90) AS k) AS cal
LEFT JOIN LATERAL (
    SELECT d.closing_balance
    FROM mv_account_day_balance d
    WHERE d.account_id = l.account_id AND d.day <= cal.day
    ORDER BY d.day DESC
    LIMIT 1                                 -- latest closing balance on or before that day
) b ON TRUE;
```

## Before: no index on `(account_id, day)`

```
->  Limit  (actual time=25.053..25.054 rows=1 loops=900)
      ->  Sort  (actual time=25.049..25.049 rows=1 loops=900)
            ->  Seq Scan on mv_account_day_balance d ...
```

Every lookup scans all 814,768 rows and sorts the matches: **about 25 ms per lookup**.
Measured on 10 loans (900 lookups); for all 61,380 lookups that extrapolates to **about 26 minutes**.

## After: one composite, covering index

```sql
CREATE UNIQUE INDEX ix_adb_account_day
    ON mv_account_day_balance (account_id, day) INCLUDE (closing_balance);
```

```
->  Limit  (actual time=0.002..0.002 rows=1 loops=61380)
      ->  Index Only Scan Backward using ix_adb_account_day on mv_account_day_balance d
            Index Cond: ((account_id = l.account_id) AND (day <= (l.granted_date - k.k)))
Execution Time: ~170 ms
```

The planner walks the index **backwards** from `(account_id, day)` and stops at the first entry.
No sort is needed, because the index order already matches `ORDER BY day DESC`. And because
`closing_balance` is stored in the index (`INCLUDE`), it is an **Index Only Scan**: the table is
never read. Each lookup takes about 0.002 ms, so all 61,380 take **about 0.17 s**, roughly
9,000 times faster.

Why this column order: equality column first (`account_id`), range/sort column second (`day`).
`VACUUM ANALYZE` after building the materialized view refreshes the visibility map, which is
what lets PostgreSQL skip the table.

Measured on PostgreSQL 16 with default settings (`EXPLAIN (ANALYZE, COSTS OFF)`). Absolute
times depend on the machine; the ratio does not.
