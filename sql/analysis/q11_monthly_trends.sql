/* Q11. Bank-wide monthly trends 1993-1998: total client balances, active
   accounts, new accounts and new loans, with year-on-year growth.
   Balances come from mv_account_month_end (every account x month since
   opening, last closing balance carried forward through quiet months).
   "Active" = at least one booking that is not interest or a bank fee.
   Note what the data shows: no new accounts at all in 1998 (the extract's
   cut-off) and a balance drop every January.
   Technique: pre-built calendar table, LEFT JOINs, LAG(12) for YoY. */
SET search_path = bank;

WITH months AS (
    SELECT m::DATE AS month
    FROM generate_series(TIMESTAMP '1993-01-01', TIMESTAMP '1998-12-01', INTERVAL '1 month') AS m
),
deposits AS (
    SELECT month, sum(month_end_balance) AS total_balance_czk, count(*) AS open_accounts
    FROM mv_account_month_end GROUP BY month
),
active AS (
    SELECT date_trunc('month', trans_date)::DATE AS month,
           count(DISTINCT account_id)           AS active_accounts
    FROM transaction
    WHERE operation NOT IN ('interest', 'bank fee')
    GROUP BY 1
),
new_accounts AS (
    SELECT date_trunc('month', opened_date)::DATE AS month, count(*) AS new_accounts
    FROM account GROUP BY 1
),
new_loans AS (
    SELECT date_trunc('month', granted_date)::DATE AS month, count(*) AS new_loans,
           sum(amount) AS new_loan_volume_czk
    FROM loan GROUP BY 1
)
SELECT m.month,
       round(d.total_balance_czk / 1e6, 2)                               AS total_balance_czk_m,
       d.open_accounts,
       COALESCE(a.active_accounts, 0)                                    AS active_accounts,
       COALESCE(na.new_accounts, 0)                                      AS new_accounts,
       COALESCE(nl.new_loans, 0)                                         AS new_loans,
       round(COALESCE(nl.new_loan_volume_czk, 0) / 1e6, 2)               AS new_loan_repayments_czk_m,
       round(100 * (d.total_balance_czk / lag(d.total_balance_czk, 12) OVER (ORDER BY m.month) - 1), 1)
                                                                         AS balance_yoy_pct
FROM months m
LEFT JOIN deposits     d  USING (month)
LEFT JOIN active       a  USING (month)
LEFT JOIN new_accounts na USING (month)
LEFT JOIN new_loans    nl USING (month)
ORDER BY m.month;
