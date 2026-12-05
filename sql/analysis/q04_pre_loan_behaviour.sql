/* Q4. What did the accounts of troubled loans look like in the 90 days
   BEFORE the loan was granted? Medians (robust to outliers) and shares.
   Balances are reconstructed END-OF-DAY balances (mv_loan_daily_balance).
   Technique: ordered-set aggregates (percentile_cont), FILTER, and a
   LATERAL VALUES "unpivot" to turn one wide row per group into a long
   (feature, repaid, defaulted) table. */
SET search_path = bank;

WITH g AS (
    SELECT is_default,
           count(*)                                                                AS loans,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY avg_balance_90d)            AS avg_balance,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY min_balance_90d)            AS min_balance,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY balance_to_payment)         AS balance_to_payment,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY min_balance_to_payment)     AS min_balance_to_payment,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY payment_to_inflow)          AS payment_to_inflow,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY monthly_inflow)             AS monthly_inflow,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY amount)                     AS loan_amount,
           avg((days_negative_90d > 0)::INT)                                       AS share_any_negative_day,
           avg((n_penalty_interest_90d > 0)::INT)                                  AS share_penalty_interest,
           avg(had_card::INT)                                                      AS share_with_card,
           avg(is_joint_account::INT)                                              AS share_joint_account,
           avg(cash_withdrawal_share)                                              AS cash_withdrawal_share,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY owner_age)                  AS owner_age
    FROM mv_loan_features
    GROUP BY is_default
),
long AS (
    SELECT g.is_default, f.ord, f.feature, f.kind, f.value
    FROM g
    CROSS JOIN LATERAL (VALUES
        ( 1, 'Loans (count)',                         'count',  g.loans::FLOAT8),
        ( 2, 'Median average balance (CZK)',          'median', g.avg_balance),
        ( 3, 'Median minimum balance (CZK)',          'median', g.min_balance),
        ( 4, 'Median average balance / instalment (x)', 'median', g.balance_to_payment),
        (4.5, 'Median minimum balance / instalment (x)', 'median', g.min_balance_to_payment),
        ( 5, 'Median instalment / monthly inflow',    'median', g.payment_to_inflow),
        ( 6, 'Median monthly inflow (CZK)',           'median', g.monthly_inflow),
        ( 7, 'Median loan amount (CZK)',              'median', g.loan_amount),
        ( 8, 'Share with a negative-balance day',     'share',  g.share_any_negative_day),
        ( 9, 'Share charged penalty interest',        'share',  g.share_penalty_interest),
        (10, 'Share holding a card',                  'share',  g.share_with_card),
        (11, 'Share on a joint account',              'share',  g.share_joint_account),
        (12, 'Cash withdrawals / client debits',      'mean',   g.cash_withdrawal_share),
        (13, 'Median owner age (years)',              'median', g.owner_age)
    ) AS f(ord, feature, kind, value)
)
SELECT feature,
       kind,
       round(max(value) FILTER (WHERE NOT is_default)::NUMERIC, 3) AS repaid_or_current,
       round(max(value) FILTER (WHERE is_default)::NUMERIC, 3)     AS defaulted
FROM long
GROUP BY ord, feature, kind
ORDER BY ord;
