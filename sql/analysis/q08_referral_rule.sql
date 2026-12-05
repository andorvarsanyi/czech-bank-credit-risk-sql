/* Q8. A simple, explainable pre-grant rule:
       "refer the application to a credit officer if the account's minimum
        end-of-day balance in the last 90 days was below T CZK"
   evaluated for a grid of thresholds T, with the full confusion matrix,
   Wilson 95% intervals (Wilson, 1927; Brown, Cai & DasGupta, 2001), the
   share of troubled VOLUME caught, and the MARGINAL default rate of the
   loans added by each step (if it falls below the 11.1% average, the step
   refers more good than troubled loans than random review would).
   Technique: generate_series parameter grid, FILTER, LAG, a SQL function.
   In-sample: q13 chooses the cut-off on 1993-96 loans only and tests it on 1997. */
SET search_path = bank;

CREATE OR REPLACE FUNCTION pg_temp.wilson(k NUMERIC, n NUMERIC, side INT)
RETURNS NUMERIC LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN n = 0 THEN NULL ELSE round(100 * (
        (k/n + 1.96^2/(2*n)) + side * 1.96 * sqrt((k/n)*(1-k/n)/n + 1.96^2/(4*n*n))
    ) / (1 + 1.96^2/n), 1) END
$$;

WITH grid AS (
    SELECT t AS threshold_czk FROM generate_series(0, 40000, 500) AS t
),
eval AS (
    SELECT g.threshold_czk,
           count(*)                                                          AS loans,
           count(*) FILTER (WHERE f.is_default)                              AS defaults,
           count(*) FILTER (WHERE f.min_balance_90d <  g.threshold_czk AND f.is_default)     AS tp,
           count(*) FILTER (WHERE f.min_balance_90d <  g.threshold_czk AND NOT f.is_default) AS fp,
           count(*) FILTER (WHERE f.min_balance_90d >= g.threshold_czk AND f.is_default)     AS fn,
           count(*) FILTER (WHERE f.min_balance_90d >= g.threshold_czk AND NOT f.is_default) AS tn,
           sum(f.amount) FILTER (WHERE f.min_balance_90d < g.threshold_czk AND f.is_default)
             / sum(f.amount) FILTER (WHERE f.is_default)                     AS volume_caught
    FROM grid g CROSS JOIN mv_loan_features f
    GROUP BY g.threshold_czk
)
SELECT threshold_czk,
       tp + fp                                                    AS referred,
       round(100.0 * (tp + fp) / loans, 1)                        AS pct_referred,
       tp, fp, fn, tn,
       round(100.0 * tp / defaults, 1)                            AS pct_defaults_caught,
       pg_temp.wilson(tp, defaults, -1)                           AS caught_ci_low,
       pg_temp.wilson(tp, defaults,  1)                           AS caught_ci_high,
       round(100 * volume_caught, 1)                              AS pct_troubled_volume_caught,
       round(100.0 * tp / NULLIF(tp + fp, 0), 1)                  AS default_rate_referred_pct,
       round(100.0 * fn / NULLIF(fn + tn, 0), 1)                  AS default_rate_auto_approved_pct,
       pg_temp.wilson(fn, fn + tn, -1)                            AS auto_ci_low,
       pg_temp.wilson(fn, fn + tn,  1)                            AS auto_ci_high,
       round(100.0 * (tp - lag(tp) OVER w)
             / NULLIF((tp + fp) - lag(tp + fp) OVER w, 0), 1)     AS marginal_default_rate_pct
FROM eval
WINDOW w AS (ORDER BY threshold_czk)
ORDER BY threshold_czk;
