/* =====================================================================
   06_data_quality.sql — automated data-quality checks
   ---------------------------------------------------------------------
   Keys, types and simple rules are already enforced by constraints
   (02_core_schema.sql). These checks cover rules that span tables or
   compare staging with the clean layer. Every row returned is one check;
   failing_rows must be 0. tests/test_data_quality.py runs this file in CI.
   ===================================================================== */
SET search_path = bank;

SELECT check_name, failing_rows
FROM (
    -- completeness: nothing lost between staging and the clean layer
    SELECT 1 AS ord, 'row counts: staging = clean (all 8 tables)' AS check_name,
           (SELECT count(*) FROM (VALUES
               ((SELECT count(*) FROM staging.district) - (SELECT count(*) FROM district)),
               ((SELECT count(*) FROM staging.account)  - (SELECT count(*) FROM account)),
               ((SELECT count(*) FROM staging.client)   - (SELECT count(*) FROM client)),
               ((SELECT count(*) FROM staging.disp)     - (SELECT count(*) FROM disposition)),
               ((SELECT count(*) FROM staging.card)     - (SELECT count(*) FROM card)),
               ((SELECT count(*) FROM staging.loan)     - (SELECT count(*) FROM loan)),
               ((SELECT count(*) FROM staging."order")  - (SELECT count(*) FROM permanent_order)),
               ((SELECT count(*) FROM staging.trans)    - (SELECT count(*) FROM transaction))
           ) d(diff) WHERE diff <> 0) AS failing_rows

    -- mapping: every non-blank Czech code received an English label
    UNION ALL
    SELECT 2, 'transaction purpose codes all translated',
           count(*)
    FROM staging.trans s JOIN transaction t ON t.trans_id = s.trans_id::INT
    WHERE NULLIF(trim(s.k_symbol), '') IS NOT NULL AND t.purpose IS NULL

    UNION ALL
    SELECT 3, 'transaction operation codes all translated',
           count(*) FROM transaction WHERE operation IS NULL

    -- business rules across tables
    UNION ALL
    SELECT 4, 'every account has an owner',
           count(*) FROM account a
    WHERE NOT EXISTS (SELECT 1 FROM disposition d WHERE d.account_id = a.account_id AND d.role = 'OWNER')

    UNION ALL
    SELECT 5, 'loan granted after account opened',
           count(*) FROM loan l JOIN account a USING (account_id) WHERE l.granted_date <= a.opened_date

    UNION ALL
    SELECT 6, 'card issued on/after account opened',
           count(*) FROM card k JOIN disposition d USING (disp_id) JOIN account a USING (account_id)
    WHERE k.issued_date < a.opened_date

    UNION ALL
    SELECT 7, 'no transaction before account opened',
           count(*) FROM transaction t JOIN account a USING (account_id) WHERE t.trans_date < a.opened_date

    UNION ALL
    SELECT 8, 'client born before account opened',
           count(*) FROM client c JOIN disposition d USING (client_id) JOIN account a USING (account_id)
    WHERE c.birth_date >= a.opened_date

    UNION ALL
    SELECT 9, 'instalment x duration = loan amount',
           count(*) FROM loan WHERE abs(monthly_payment * duration_months - amount) > 0.01

    UNION ALL
    SELECT 10, 'transactions within 1993-1998',
           count(*) FROM transaction WHERE trans_date NOT BETWEEN DATE '1993-01-01' AND DATE '1998-12-31'

    UNION ALL
    SELECT 12, 'standing-order purpose codes all translated',
           count(*) FROM staging."order" s JOIN permanent_order o ON o.order_id = s.order_id::INT
    WHERE NULLIF(trim(s.k_symbol), '') IS NOT NULL AND o.purpose IS NULL

    UNION ALL
    SELECT 13, 'closing balances: fallback to trans_id order on < 0.01% of days',
           (SELECT CASE WHEN count(*) FILTER (WHERE resolution LIKE 'fallback%') > 0.0001 * count(*)
                        THEN count(*) FILTER (WHERE resolution LIKE 'fallback%') ELSE 0 END
            FROM mv_account_day_balance)

    UNION ALL
    SELECT 14, 'every account-day satisfies opening + net = closing',
           count(*) FROM mv_account_day_balance WHERE opening_balance + net_amount <> closing_balance

    UNION ALL
    SELECT 15, 'no look-ahead: balance history ends before the grant date',
           count(*) FROM mv_loan_daily_balance d JOIN loan l USING (loan_id) WHERE d.day >= l.granted_date

    UNION ALL
    SELECT 16, 'smoothed WoE distributions sum to 1 per feature',
           (SELECT count(*) FROM (
                SELECT feature,
                       sum((good + 0.5) / (tg + 0.5 * k)) AS s_good,
                       sum((bad  + 0.5) / (tb + 0.5 * k)) AS s_bad
                FROM (SELECT *, sum(good) OVER f AS tg, sum(bad) OVER f AS tb, count(*) OVER f AS k
                      FROM v_woe_bins WINDOW f AS (PARTITION BY feature)) z
                GROUP BY feature) x
            WHERE abs(s_good - 1) > 1e-9 OR abs(s_bad - 1) > 1e-9)

    UNION ALL
    SELECT 11, 'loan features: one row per loan, full 90-day balance history',
           (SELECT count(*) FROM loan) - (SELECT count(*) FROM mv_loan_features)
           + (SELECT count(*) FROM (SELECT loan_id FROM mv_loan_daily_balance
                                    GROUP BY loan_id HAVING count(*) <> 90) x)
) checks
ORDER BY ord;
