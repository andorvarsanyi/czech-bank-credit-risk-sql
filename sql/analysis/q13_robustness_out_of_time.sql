/* Q13. Does the minimum-balance signal survive tougher tests?
   The label "troubled = status B or D at end-1998" mixes finished and
   still-running loans, and every result so far is in-sample. So the same
   measures are recomputed on:
     all loans            A+C vs B+D (the main analysis)
     finished loans only  A vs B: outcome fully observed (the standard
                          PKDD'99 task)
     seasoned 1993-1997   drops the 1998 vintage, which has had no time to go bad
     development 1993-96  the cut-off is CHOSEN here, maximising
                          (share of troubled caught - share of good referred), i.e. KS
     out-of-time 1997     the development cut-off is APPLIED, unchanged, to the
                          1997 vintage the choice never saw
   Measures: AUC (rank-sum) of the minimum balance and of minimum balance /
   instalment, and the referral rule's referred / caught shares.
   Technique: sample membership via LATERAL VALUES, parameter grid, DISTINCT ON. */
SET search_path = bank;

WITH samples AS (
    SELECT s.sample, s.ord, f.*
    FROM mv_loan_features f
    CROSS JOIN LATERAL (VALUES
        (1, 'all loans (A+C vs B+D)', TRUE),
        (2, 'finished loans only (A vs B)', f.is_finished),
        (3, 'seasoned vintages 1993-1997', f.vintage_year <= 1997),
        (4, 'development 1993-1996', f.vintage_year <= 1996),
        (5, 'out-of-time 1997', f.vintage_year = 1997)
    ) AS s(ord, sample, member)
    WHERE s.member
),
auc AS (
    SELECT sample, metric,
           (sum(r) FILTER (WHERE is_default) - nb * (nb + 1) / 2.0) / (nb * ng) AS auc_low_is_risky
    FROM (
        SELECT sample, metric, is_default,
               count(*) FILTER (WHERE is_default)     OVER (PARTITION BY sample, metric) AS nb,
               count(*) FILTER (WHERE NOT is_default) OVER (PARTITION BY sample, metric) AS ng,
               -- rank from high to low value: low balance = risky = high rank
               rank() OVER (PARTITION BY sample, metric ORDER BY x DESC)
                 + (count(*) OVER (PARTITION BY sample, metric, x) - 1) / 2.0 AS r
        FROM samples
        CROSS JOIN LATERAL (VALUES ('min_balance_90d', min_balance_90d::FLOAT8),
                                   ('min_balance_to_payment', min_balance_to_payment::FLOAT8)) v(metric, x)
    ) z
    GROUP BY sample, metric, nb, ng
),
dev_cutoff AS (                 -- KS-optimal threshold on the development sample only
    SELECT DISTINCT ON (1) 1 AS k, t AS threshold
    FROM generate_series(0, 60000, 500) t
    CROSS JOIN LATERAL (
        SELECT avg((min_balance_90d < t)::INT) FILTER (WHERE is_default)
             - avg((min_balance_90d < t)::INT) FILTER (WHERE NOT is_default) AS ks
        FROM samples WHERE sample = 'development 1993-1996'
    ) e
    ORDER BY 1, e.ks DESC, t
),
rule AS (
    SELECT s.ord, s.sample, d.threshold AS dev_threshold_czk,
           count(*)                                         AS loans,
           sum(s.is_default::INT)                           AS troubled,
           round(100 * avg(s.is_default::INT), 1)           AS troubled_rate_pct,
           round(100 * avg((s.min_balance_90d < 10000)::INT), 1)                              AS pct_referred_10k,
           round(100 * avg((s.min_balance_90d < 10000)::INT) FILTER (WHERE s.is_default), 1)  AS pct_caught_10k,
           round(100 * avg((s.min_balance_90d < d.threshold)::INT), 1)                        AS pct_referred_dev_cutoff,
           round(100 * avg((s.min_balance_90d < d.threshold)::INT) FILTER (WHERE s.is_default), 1) AS pct_caught_dev_cutoff
    FROM samples s CROSS JOIN dev_cutoff d
    GROUP BY s.ord, s.sample, d.threshold
)
SELECT r.sample, r.loans, r.troubled, r.troubled_rate_pct,
       round(a1.auc_low_is_risky::NUMERIC, 3) AS auc_min_balance,
       round(a2.auc_low_is_risky::NUMERIC, 3) AS auc_min_balance_to_payment,
       r.pct_referred_10k, r.pct_caught_10k,
       r.dev_threshold_czk, r.pct_referred_dev_cutoff, r.pct_caught_dev_cutoff
FROM rule r
JOIN auc a1 ON a1.sample = r.sample AND a1.metric = 'min_balance_90d'
JOIN auc a2 ON a2.sample = r.sample AND a2.metric = 'min_balance_to_payment'
ORDER BY r.ord;
