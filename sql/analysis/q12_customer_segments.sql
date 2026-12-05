/* Q12. Who are the bank's clients, and who holds which product?
   Account owners by age band, with product penetration (ever held a loan,
   card or standing order in the data) and wealth (average of the twelve
   1998 month-end balances, quiet months carried forward).
   Technique: CASE bucketing, conditional aggregation, EXISTS
   semi-joins, GROUPING SETS for subtotals in the same result. */
SET search_path = bank;

WITH owner AS (
    SELECT a.account_id, c.gender,
           date_part('year', age(DATE '1998-12-31', c.birth_date))::INT AS age_end_1998
    FROM account a
    JOIN disposition d ON d.account_id = a.account_id AND d.role = 'OWNER'
    JOIN client c      ON c.client_id = d.client_id
),
wealth AS (
    SELECT account_id, avg(month_end_balance) AS avg_balance_1998
    FROM mv_account_month_end
    WHERE month >= DATE '1998-01-01'
    GROUP BY account_id
),
base AS (
    SELECT o.account_id, o.gender,
           CASE WHEN o.age_end_1998 < 25 THEN '1: under 25'
                WHEN o.age_end_1998 < 35 THEN '2: 25-34'
                WHEN o.age_end_1998 < 50 THEN '3: 35-49'
                WHEN o.age_end_1998 < 65 THEN '4: 50-64'
                ELSE                          '5: 65+' END                     AS age_band,
           EXISTS (SELECT 1 FROM loan l WHERE l.account_id = o.account_id)      AS has_loan,
           EXISTS (SELECT 1 FROM disposition x JOIN card k USING (disp_id)
                   WHERE x.account_id = o.account_id)                           AS has_card,
           EXISTS (SELECT 1 FROM permanent_order p WHERE p.account_id = o.account_id) AS has_standing_order,
           w.avg_balance_1998
    FROM owner o
    LEFT JOIN wealth w USING (account_id)
)
SELECT COALESCE(age_band, 'All ages')             AS age_band,
       COALESCE(gender, 'All')                    AS gender,
       count(*)                                   AS accounts,
       round(100.0 * avg(has_loan::INT), 1)       AS pct_with_loan,
       round(100.0 * avg(has_card::INT), 1)       AS pct_with_card,
       round(100.0 * avg(has_standing_order::INT), 1) AS pct_with_standing_order,
       round(avg(avg_balance_1998))               AS avg_balance_1998_czk
FROM base
GROUP BY GROUPING SETS ((age_band, gender), (age_band), ())
ORDER BY age_band NULLS LAST, gender NULLS LAST;
