/* Q2. Default rate by vintage (year the loan was granted).
   Why it matters: the label is "status at the end of 1998". Young loans
   have had little time to go wrong (right-censoring), so a falling
   default rate for recent vintages is NOT evidence of better lending.
   Technique: GROUP BY with FILTER, plus window functions over the
   grouped result for portfolio shares and a running total. */
SET search_path = bank;

SELECT vintage_year,
       count(*)                                               AS loans,
       count(*) FILTER (WHERE status = 'A')                   AS finished_repaid,
       count(*) FILTER (WHERE status = 'B')                   AS finished_unpaid,
       count(*) FILTER (WHERE status = 'C')                   AS running_ok,
       count(*) FILTER (WHERE status = 'D')                   AS running_in_arrears,
       round(100.0 * avg(is_default::INT), 1)                 AS default_rate_pct,
       round(100.0 * avg(is_finished::INT), 1)                AS share_finished_pct,
       round(avg(amount))                                     AS avg_amount_czk,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1)     AS share_of_loans_pct,
       sum(count(*)) OVER (ORDER BY vintage_year)             AS cumulative_loans
FROM v_loan
GROUP BY vintage_year
ORDER BY vintage_year;
