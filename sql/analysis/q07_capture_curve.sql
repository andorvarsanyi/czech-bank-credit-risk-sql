/* Q7. Capture curve (cumulative accuracy profile): if the bank reviewed the
   riskiest x% of applications by one characteristic, what share of all
   troubled loans would it catch? Loans with the SAME value are reviewed
   together (a bank cannot review half of a group it cannot tell apart),
   so the curve steps at each distinct value.
   Technique: GROUP BY value, then running SUMs with window functions. */
SET search_path = bank;

WITH scored AS (
    SELECT feature, is_default,
           -- riskier end first: low balances / cushions, high instalment burden
           CASE feature WHEN 'payment_to_inflow' THEN -x ELSE x END AS risk_order
    FROM v_feature_long
    WHERE feature IN ('min_balance_90d', 'min_balance_to_payment', 'balance_to_payment', 'payment_to_inflow')
),
by_value AS (                    -- one row per distinct value: ties stay together
    SELECT feature, risk_order, count(*) AS n, sum(is_default::INT) AS bad
    FROM scored GROUP BY feature, risk_order
),
cum AS (
    SELECT feature, risk_order,
           sum(n)   OVER w AS reviewed,
           sum(bad) OVER w AS caught,
           sum(n)   OVER (PARTITION BY feature) AS total,
           sum(bad) OVER (PARTITION BY feature) AS total_bad
    FROM by_value
    WINDOW w AS (PARTITION BY feature ORDER BY risk_order ROWS UNBOUNDED PRECEDING)
)
SELECT feature,
       reviewed                                AS applications_reviewed,
       round(100.0 * reviewed / total, 2)      AS pct_reviewed,
       caught                                  AS defaults_caught,
       round(100.0 * caught / total_bad, 2)    AS pct_defaults_caught
FROM cum
ORDER BY feature, reviewed;
