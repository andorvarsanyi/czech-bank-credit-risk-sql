/* Q9. The 90 days before the grant, day by day: median end-of-day balance
   (with the 10th, 25th and 75th percentiles) of troubled loans vs. the rest.
   Built on mv_loan_daily_balance (sql/05_views.sql). */
SET search_path = bank;

SELECT -d.days_before_grant                                              AS day_relative_to_grant,
       CASE WHEN l.is_default THEN 'troubled (B/D)' ELSE 'repaid or current (A/C)' END AS outcome,
       count(*)                                                          AS loans,
       percentile_cont(0.10) WITHIN GROUP (ORDER BY d.balance)           AS p10_balance,
       percentile_cont(0.25) WITHIN GROUP (ORDER BY d.balance)           AS p25_balance,
       percentile_cont(0.50) WITHIN GROUP (ORDER BY d.balance)           AS median_balance,
       percentile_cont(0.75) WITHIN GROUP (ORDER BY d.balance)           AS p75_balance
FROM mv_loan_daily_balance d
JOIN loan l USING (loan_id)
GROUP BY 1, 2
ORDER BY 2, 1;
