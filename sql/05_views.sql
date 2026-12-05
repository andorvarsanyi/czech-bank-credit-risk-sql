/* =====================================================================
   05_views.sql — analytical layer
   ---------------------------------------------------------------------
   mv_account_day_balance  one row per account and booking day: opening
                           and closing balance, rebuilt from the chain of
                           balances (bookings have no time stamp, and
                           trans_id is NOT chronological)
   mv_account_month_end    every account x month since opening, month-end
                           balance carried forward through quiet months
   v_loan                  one row per loan: loan, owner, branch + home district
   mv_loan_daily_balance   end-of-day balance for each of the 90 days
                           before the loan was granted
   mv_loan_features        behavioural features per loan
   v_feature_long          features in long format, with their information group
   v_woe_bins              coarse classes and Weight of Evidence

   Why 90 days? The shortest gap between account opening and loan grant is
   102 days, so every loan has a complete 90-day history; only bookings
   strictly before the grant date are used.
   ===================================================================== */
SET search_path = bank;

DROP MATERIALIZED VIEW IF EXISTS mv_loan_features CASCADE;
DROP MATERIALIZED VIEW IF EXISTS mv_loan_daily_balance CASCADE;
DROP MATERIALIZED VIEW IF EXISTS mv_account_month_end CASCADE;
DROP MATERIALIZED VIEW IF EXISTS mv_account_day_balance CASCADE;
DROP VIEW IF EXISTS v_loan CASCADE;

-- ---------------------------------------------------------------------
-- mv_account_day_balance
-- Within a day the bookings form a chain: each booking starts from the
-- balance the previous one ended at (balance_before = balance_after - amount).
-- The day's CLOSING balance is the chain end: a balance_after that no other
-- booking of that day starts from.
--   1. exactly one chain end (99.7% of days)          -> use it
--   2. several or none (e.g. +5,000 then -5,000)      -> the candidate closest
--      to previous day's close + today's net amount
--   3. still undecided                                -> last trans_id (flagged)
-- The opening balance is then closing - net amount, so the day always
-- satisfies the accounting identity.
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_account_day_balance AS
WITH r AS (
    SELECT account_id, trans_id, trans_date, balance_after, signed_amount,
           balance_after - signed_amount AS balance_before
    FROM transaction
),
day AS (
    SELECT account_id, trans_date,
           count(*)                                                   AS n_bookings,
           sum(signed_amount)                                         AS net_amount,
           (array_agg(balance_after ORDER BY trans_id DESC))[1]       AS last_id_balance
    FROM r
    GROUP BY account_id, trans_date
),
chain_end AS (               -- candidate closing balances
    SELECT r.account_id, r.trans_date, r.balance_after
    FROM r
    WHERE NOT EXISTS (SELECT 1 FROM r r2
                      WHERE r2.account_id = r.account_id AND r2.trans_date = r.trans_date
                        AND r2.trans_id <> r.trans_id AND r2.balance_before = r.balance_after)
),
ends AS (
    SELECT account_id, trans_date, count(*) AS n_ends, min(balance_after) AS only_end
    FROM chain_end GROUP BY account_id, trans_date
),
pass1 AS (                   -- unique chain end where it exists
    SELECT d.*, CASE WHEN e.n_ends = 1 THEN e.only_end END AS closing_unique
    FROM day d LEFT JOIN ends e USING (account_id, trans_date)
),
pass2 AS (                   -- previous day's unique close, for the ambiguous days
    SELECT p.*,
           lag(closing_unique) OVER (PARTITION BY account_id ORDER BY trans_date) AS prev_close
    FROM pass1 p
),
pass3 AS (                   -- ambiguous day: the booking balance closest to prev close + net
    SELECT p.*,
           CASE WHEN p.closing_unique IS NULL AND p.prev_close IS NOT NULL THEN
               (SELECT x.balance_after FROM transaction x      -- the table, so the index is used
                 WHERE x.account_id = p.account_id AND x.trans_date = p.trans_date
                 ORDER BY abs(x.balance_after - (p.prev_close + p.net_amount)), x.balance_after
                 LIMIT 1)
           END AS closing_tiebreak
    FROM pass2 p
),
resolved AS (
    SELECT p.*,
           COALESCE(p.closing_unique, p.closing_tiebreak, p.last_id_balance) AS closing,
           CASE WHEN p.closing_unique   IS NOT NULL THEN 'unique chain end'
                WHEN p.closing_tiebreak IS NOT NULL THEN 'previous close + net'
                ELSE 'fallback: last trans_id' END                          AS method
    FROM pass3 p
)
SELECT account_id,
       trans_date              AS day,
       n_bookings,
       net_amount,
       closing - net_amount    AS opening_balance,
       closing                 AS closing_balance,
       method                  AS resolution
FROM resolved;

CREATE UNIQUE INDEX ix_adb_account_day ON mv_account_day_balance (account_id, day) INCLUDE (closing_balance);

-- ---------------------------------------------------------------------
-- mv_account_month_end: a calendar of every account x month since opening;
-- quiet months carry the last known closing balance forward.
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_account_month_end AS
WITH months AS (
    -- TIMESTAMP, not DATE: avoids time-zone / daylight-saving effects
    SELECT m::DATE AS month
    FROM generate_series(TIMESTAMP '1993-01-01', TIMESTAMP '1998-12-01', INTERVAL '1 month') AS m
)
SELECT a.account_id,
       m.month,
       COALESCE(b.closing_balance, 0) AS month_end_balance   -- 0 before the first booking
FROM account a
JOIN months m ON m.month >= date_trunc('month', a.opened_date)
LEFT JOIN LATERAL (
    SELECT d.closing_balance
    FROM mv_account_day_balance d
    WHERE d.account_id = a.account_id
      AND d.day < (m.month + INTERVAL '1 month')::DATE
    ORDER BY d.day DESC
    LIMIT 1
) b ON TRUE;

CREATE UNIQUE INDEX ON mv_account_month_end (account_id, month);

-- ---------------------------------------------------------------------
-- v_loan: the loan "master" view.
-- Two different districts exist in the data: the account's BRANCH
-- (account.district_id) and the client's HOME (client.district_id).
-- Socio-economic risk uses the borrower's home district.
-- ---------------------------------------------------------------------
CREATE VIEW v_loan AS
SELECT l.loan_id,
       l.account_id,
       l.granted_date,
       date_part('year', l.granted_date)::INT            AS vintage_year,
       l.amount,
       l.duration_months,
       l.monthly_payment,
       l.status,
       l.is_finished,
       l.is_default,
       a.statement_frequency,
       a.opened_date,
       (l.granted_date - a.opened_date)                    AS account_age_days,
       c.client_id                                         AS owner_client_id,
       c.gender                                            AS owner_gender,
       date_part('year', age(l.granted_date, c.birth_date))::INT AS owner_age,
       hd.district_id                                      AS home_district_id,
       hd.district_name                                    AS home_district,
       hd.region                                           AS home_region,
       hd.avg_salary_czk                                   AS home_avg_salary_czk,
       hd.unemployment_96_pct                              AS home_unemployment_96_pct,
       bd.district_id                                      AS branch_district_id,
       bd.region                                           AS branch_region,
       -- second authorised person (DISPONENT); the data carries no start date,
       -- so this cannot be proven to pre-date the loan
       EXISTS (SELECT 1 FROM disposition x
               WHERE x.account_id = l.account_id AND x.role = 'DISPONENT') AS is_joint_account,
       -- card issued before the loan (later cards would be look-ahead)
       EXISTS (SELECT 1 FROM disposition x JOIN card k USING (disp_id)
               WHERE x.account_id = l.account_id AND k.issued_date < l.granted_date) AS had_card
FROM loan l
JOIN account     a  USING (account_id)
JOIN disposition o  ON o.account_id = l.account_id AND o.role = 'OWNER'
JOIN client      c  ON c.client_id = o.client_id
JOIN district    hd ON hd.district_id = c.district_id
JOIN district    bd ON bd.district_id = a.district_id;

-- ---------------------------------------------------------------------
-- mv_loan_daily_balance: closing balance on each of the 90 days before the
-- grant. The calendar uses INTEGER offsets (granted_date - k): a
-- generate_series over dates becomes time-zone-aware and once dropped a day
-- around daylight saving (caught by data-quality check 11). Each day takes
-- the latest closing balance on or before it (an as-of lookup served by
-- ix_adb_account_day); 0 if the account had no booking yet.
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_loan_daily_balance AS
SELECT l.loan_id,
       cal.day,
       cal.k                         AS days_before_grant,
       COALESCE(b.closing_balance, 0) AS balance
FROM loan l
CROSS JOIN LATERAL (SELECT k, l.granted_date - k AS day FROM generate_series(1, 90) AS k) AS cal
LEFT JOIN LATERAL (
    SELECT d.closing_balance
    FROM mv_account_day_balance d
    WHERE d.account_id = l.account_id
      AND d.day <= cal.day
    ORDER BY d.day DESC
    LIMIT 1
) b ON TRUE;

CREATE INDEX ON mv_loan_daily_balance (loan_id);

-- ---------------------------------------------------------------------
-- mv_loan_features
-- ---------------------------------------------------------------------
CREATE MATERIALIZED VIEW mv_loan_features AS
WITH bal AS (
    SELECT loan_id,
           avg(balance)                                          AS avg_balance_90d,
           min(balance)                                          AS min_balance_90d,
           stddev_samp(balance)                                  AS sd_balance_90d,
           count(*) FILTER (WHERE balance < 0)                   AS days_negative_90d,
           -- trend: last 30 days vs first 30 days of the window
           avg(balance) FILTER (WHERE days_before_grant <= 30)
             - avg(balance) FILTER (WHERE days_before_grant > 60) AS balance_change_90d
    FROM mv_loan_daily_balance
    GROUP BY loan_id
),
flows AS (
    -- COALESCE: an account with no credits (or debits) has a flow of 0, not NULL
    SELECT l.loan_id,
           count(t.trans_id)                                                     AS n_trans_90d,
           COALESCE(sum(t.amount) FILTER (WHERE t.direction = 'credit'
                       AND t.purpose IS DISTINCT FROM 'interest credited'), 0) / 3.0 AS monthly_inflow,
           COALESCE(sum(t.amount) FILTER (WHERE t.direction = 'debit'
                       AND t.operation <> 'bank fee'), 0) / 3.0                  AS monthly_outflow,
           -- share of the client's own debits taken out as cash (bank fees excluded)
           sum(t.amount) FILTER (WHERE t.operation = 'cash withdrawal')
             / NULLIF(sum(t.amount) FILTER (WHERE t.direction = 'debit'
                                              AND t.operation <> 'bank fee'), 0) AS cash_withdrawal_share,
           count(t.trans_id) FILTER (WHERE t.purpose = 'penalty interest')       AS n_penalty_interest_90d
    FROM loan l
    LEFT JOIN transaction t
      ON t.account_id = l.account_id
     AND t.trans_date >= l.granted_date - 90
     AND t.trans_date <  l.granted_date
    GROUP BY l.loan_id
)
SELECT v.*,
       b.avg_balance_90d,
       b.min_balance_90d,
       b.sd_balance_90d,
       b.days_negative_90d,
       b.balance_change_90d,
       f.n_trans_90d,
       f.monthly_inflow,
       f.monthly_outflow,
       f.cash_withdrawal_share,
       f.n_penalty_interest_90d,
       -- affordability: instalment / monthly inflow, capped at 10 (zero inflow -> 10)
       CASE WHEN f.monthly_inflow > 0 THEN least(v.monthly_payment / f.monthly_inflow, 10)
            ELSE 10 END                                        AS payment_to_inflow,
       -- cushion: how many instalments the average / minimum balance covers
       b.avg_balance_90d / v.monthly_payment                   AS balance_to_payment,
       b.min_balance_90d / v.monthly_payment                   AS min_balance_to_payment
FROM v_loan v
JOIN bal   b USING (loan_id)
JOIN flows f USING (loan_id);

CREATE UNIQUE INDEX ON mv_loan_features (loan_id);

-- ---------------------------------------------------------------------
-- v_feature_long: features in long format, tagged with WHAT KIND of
-- information they are and WHETHER it is time-stamped before the grant:
--   behaviour   - from bookings in the 90 days before the grant (time-stamped)
--   loan terms  - set at origination
--   borrower    - account / borrower attributes without effective dates
--   district    - 1995/96 district statistics (a snapshot; for 1993-95
--                 loans these figures were not yet published)
-- ---------------------------------------------------------------------
CREATE VIEW v_feature_long AS
SELECT m.loan_id, m.is_default, m.status, m.vintage_year, f.feature_group, f.feature, f.x
FROM mv_loan_features m
CROSS JOIN LATERAL (VALUES
    ('behaviour',  'min_balance_90d',        m.min_balance_90d::FLOAT8),
    ('behaviour',  'min_balance_to_payment', m.min_balance_to_payment::FLOAT8),
    ('behaviour',  'avg_balance_90d',        m.avg_balance_90d::FLOAT8),
    ('behaviour',  'balance_to_payment',     m.balance_to_payment::FLOAT8),
    ('behaviour',  'sd_balance_90d',         m.sd_balance_90d::FLOAT8),
    ('behaviour',  'balance_change_90d',     m.balance_change_90d::FLOAT8),
    ('behaviour',  'payment_to_inflow',      m.payment_to_inflow::FLOAT8),
    ('behaviour',  'monthly_inflow',         m.monthly_inflow::FLOAT8),
    ('behaviour',  'monthly_outflow',        m.monthly_outflow::FLOAT8),
    ('behaviour',  'cash_withdrawal_share',  m.cash_withdrawal_share::FLOAT8),
    ('behaviour',  'n_trans_90d',            m.n_trans_90d::FLOAT8),
    ('loan terms', 'loan_amount',            m.amount::FLOAT8),
    ('loan terms', 'monthly_payment',        m.monthly_payment::FLOAT8),
    ('loan terms', 'duration_months',        m.duration_months::FLOAT8),
    ('borrower',   'owner_age',              m.owner_age::FLOAT8),
    ('borrower',   'account_age_days',       m.account_age_days::FLOAT8),
    ('district',   'home_unemployment_96',   m.home_unemployment_96_pct::FLOAT8),
    ('district',   'home_avg_salary',        m.home_avg_salary_czk::FLOAT8)
) AS f(feature_group, feature, x);

-- yes/no and categorical characteristics, same layout
CREATE VIEW v_flag_long AS
SELECT m.loan_id, m.is_default, m.status, m.vintage_year, f.feature_group, f.feature, f.val
FROM mv_loan_features m
CROSS JOIN LATERAL (VALUES
    ('behaviour', 'any_negative_day',     (m.days_negative_90d > 0)::TEXT),
    ('behaviour', 'any_penalty_interest', (m.n_penalty_interest_90d > 0)::TEXT),
    ('borrower',  'had_card',             m.had_card::TEXT),
    ('borrower',  'is_joint_account',     m.is_joint_account::TEXT),
    ('borrower',  'owner_gender',         m.owner_gender::TEXT),
    ('borrower',  'statement_frequency',  m.statement_frequency)
) AS f(feature_group, feature, val);

-- ---------------------------------------------------------------------
-- v_woe_bins: coarse classes + Weight of Evidence for every characteristic
--  * numeric: quintiles; width_bucket() on the DISTINCT 20/40/60/80th
--    percentiles keeps tied values together (NTILE would split them)
--  * yes/no and categorical: one bin per value
--  * smoothing: add 0.5 to every cell AND 0.5*K to the totals (K = number
--    of bins), so the smoothed distributions still sum to 1 and a feature
--    with one bin gets WoE = 0 exactly
--  * WoE = ln(%good / %bad): positive = safer than average
-- ---------------------------------------------------------------------
CREATE VIEW v_woe_bins AS
WITH cuts AS (
    SELECT feature,
           ARRAY(SELECT DISTINCT unnest(percentile_disc(ARRAY[0.2, 0.4, 0.6, 0.8])
                                        WITHIN GROUP (ORDER BY x)) ORDER BY 1) AS thresholds
    FROM v_feature_long
    WHERE x IS NOT NULL
    GROUP BY feature
),
numeric_agg AS (
    SELECT l.feature_group, l.feature,
           CASE WHEN l.x IS NULL THEN -1 ELSE width_bucket(l.x, c.thresholds) END AS bin,
           count(*) AS n, sum(l.is_default::INT) AS bad,
           min(l.x) AS lo, max(l.x) AS hi
    FROM v_feature_long l JOIN cuts c USING (feature)
    GROUP BY 1, 2, 3
),
all_bins AS (
    SELECT 'numeric' AS feature_type, feature_group, feature, bin,
           CASE WHEN bin = -1 THEN 'missing'
                ELSE to_char(lo, 'FM999G999G990D00') || ' to ' || to_char(hi, 'FM999G999G990D00') END AS bin_label,
           n, bad
    FROM numeric_agg
    UNION ALL
    SELECT 'flag', feature_group, feature,
           dense_rank() OVER (PARTITION BY feature ORDER BY val)::INT, val, n, bad
    FROM (SELECT feature_group, feature, val, count(*) AS n, sum(is_default::INT) AS bad
          FROM v_flag_long GROUP BY 1, 2, 3) s
),
k AS (
    SELECT feature, count(*) AS n_bins, sum(bad) AS total_bad, sum(n - bad) AS total_good
    FROM all_bins GROUP BY feature
),
dist AS (
    SELECT b.*, k.n_bins,
           (b.n - b.bad + 0.5) / (k.total_good + 0.5 * k.n_bins) AS pct_good,
           (b.bad + 0.5)       / (k.total_bad  + 0.5 * k.n_bins) AS pct_bad
    FROM all_bins b JOIN k USING (feature)
)
SELECT feature_type, feature_group, feature, bin, bin_label, n, bad,
       n - bad                                   AS good,
       round(bad::NUMERIC / n, 4)                AS default_rate,
       ln(pct_good / pct_bad)                    AS woe,
       (pct_good - pct_bad) * ln(pct_good / pct_bad) AS iv_part,
       n::NUMERIC / sum(n) OVER (PARTITION BY feature) < 0.05 AS small_bin   -- < 5% of loans
FROM dist;
