/* Q10. Data-quality control: do the account balances reconcile?
   Each booking day's opening balance (from mv_account_day_balance, where
   the intra-day order is rebuilt from the balance chain) should equal the
   previous booking day's closing balance. Every day-to-day link is
   classified as an exact match, a rounding difference (<= 0.50 CZK) or a
   material break, with the size distribution.
   An earlier version picked the day's closing balance with min() over the
   chain ends and reported 1,783 "breaks"; most were artefacts of that
   shortcut. The remaining material breaks come in offsetting pairs
   (+x then -x a few days later): one misstated balance, later corrected.
   Technique: LAG over a per-account window, percentile_cont, FILTER. */
SET search_path = bank;

WITH links AS (
    SELECT account_id, day, resolution,
           opening_balance - lag(closing_balance) OVER w        AS diff
    FROM mv_account_day_balance
    WINDOW w AS (PARTITION BY account_id ORDER BY day)
),
classified AS (
    SELECT *,
           CASE WHEN diff = 0              THEN '1 exact match'
                WHEN abs(diff) <= 0.50     THEN '2 rounding (<= 0.50 CZK)'
                ELSE                            '3 material break' END AS result
    FROM links
    WHERE diff IS NOT NULL
)
SELECT result,
       count(*)                                              AS day_links,
       round(100.0 * count(*) / sum(count(*)) OVER (), 2)    AS pct_of_links,
       count(DISTINCT account_id)                            AS accounts_affected,
       round(sum(abs(diff)), 2)                              AS total_abs_diff_czk,
       round(percentile_cont(0.5)  WITHIN GROUP (ORDER BY abs(diff))::NUMERIC, 2) AS median_abs_diff_czk,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY abs(diff))::NUMERIC, 2) AS p95_abs_diff_czk,
       count(*) FILTER (WHERE resolution <> 'unique chain end') AS links_on_ambiguous_days
FROM classified
GROUP BY result
ORDER BY result;
