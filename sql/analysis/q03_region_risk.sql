/* Q3. Does geography matter? Default rate by the borrower's HOME region
   (client.district_id; account.district_id is the branch), with the local
   economy next to it. A Wilson 95% interval (Wilson, 1927) is computed in
   SQL, because with 30-150 loans per region a raw rate alone misleads.
   The 1998 vintage share is shown too: young loans have had less time to
   go bad, so a region with many 1998 loans looks safer than it is.
   Technique: CTE + aggregate + closed-form interval arithmetic. */
SET search_path = bank;

WITH r AS (
    SELECT home_region                              AS region,
           count(*)                                 AS loans,
           sum(is_default::INT)                     AS defaults,
           avg(home_avg_salary_czk)                 AS avg_salary_czk,
           avg(home_unemployment_96_pct)            AS avg_unemployment_96_pct,
           avg((vintage_year = 1998)::INT)          AS share_1998_vintage
    FROM v_loan
    GROUP BY home_region
)
SELECT region,
       loans,
       defaults,
       round(100.0 * defaults / loans, 1)                                       AS default_rate_pct,
       round(100 * ((p + z*z/(2*n)) - z * sqrt(p*(1-p)/n + z*z/(4*n*n))) / (1 + z*z/n), 1) AS ci_low_pct,
       round(100 * ((p + z*z/(2*n)) + z * sqrt(p*(1-p)/n + z*z/(4*n*n))) / (1 + z*z/n), 1) AS ci_high_pct,
       round(avg_salary_czk)                                                    AS avg_salary_czk,
       round(avg_unemployment_96_pct, 2)                                        AS avg_unemployment_96_pct,
       round(100 * share_1998_vintage, 1)                                       AS pct_1998_vintage
FROM r
CROSS JOIN LATERAL (SELECT defaults::NUMERIC / loans AS p, loans::NUMERIC AS n, 1.96::NUMERIC AS z) k
ORDER BY default_rate_pct DESC;
