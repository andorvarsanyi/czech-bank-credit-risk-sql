/* Q1. Portfolio at a glance: the KPIs a management dashboard would open with.
   Technique: scalar subqueries + FILTER aggregates, UNION ALL into a tidy
   (metric, value) table that is easy to export or chart. */
SET search_path = bank;

WITH kpi AS (
    SELECT
        (SELECT count(*) FROM client)                                       AS clients,
        (SELECT count(*) FROM account)                                      AS accounts,
        (SELECT count(*) FROM transaction)                                  AS transactions,
        (SELECT count(*) FROM loan)                                         AS loans,
        (SELECT sum(amount) FROM loan)                                      AS loan_volume_czk,   -- amount = instalment x months: total contractual repayments, not principal
        (SELECT avg(is_default::INT) FROM loan)                             AS default_rate,
        (SELECT sum(amount) FILTER (WHERE is_default) / sum(amount) FROM loan) AS default_rate_by_volume,
        (SELECT count(DISTINCT account_id) FROM loan)::NUMERIC
            / (SELECT count(*) FROM account)                                AS share_accounts_with_loan,
        (SELECT count(DISTINCT d.account_id) FROM card c JOIN disposition d USING (disp_id))::NUMERIC
            / (SELECT count(*) FROM account)                                AS share_accounts_with_card,
        (SELECT count(DISTINCT account_id) FROM permanent_order)::NUMERIC
            / (SELECT count(*) FROM account)                                AS share_accounts_with_standing_order,
        (SELECT count(*) FROM v_loan WHERE owner_age < 18)                  AS loans_to_owners_under_18,
        (SELECT count(*) FROM v_loan WHERE home_district_id <> branch_district_id) AS loans_branch_outside_home_district
)
SELECT 'clients' AS metric, clients::NUMERIC AS value FROM kpi
UNION ALL SELECT 'accounts', accounts FROM kpi
UNION ALL SELECT 'transactions', transactions FROM kpi
UNION ALL SELECT 'loans', loans FROM kpi
UNION ALL SELECT 'contractual_repayments_czk_m', round(loan_volume_czk / 1e6, 1) FROM kpi
UNION ALL SELECT 'default_rate_pct', round(100 * default_rate, 1) FROM kpi
UNION ALL SELECT 'default_rate_by_volume_pct', round(100 * default_rate_by_volume, 1) FROM kpi
UNION ALL SELECT 'accounts_with_loan_pct', round(100 * share_accounts_with_loan, 1) FROM kpi
UNION ALL SELECT 'accounts_with_card_pct', round(100 * share_accounts_with_card, 1) FROM kpi
UNION ALL SELECT 'accounts_with_standing_order_pct', round(100 * share_accounts_with_standing_order, 1) FROM kpi
UNION ALL SELECT 'loans_to_owners_under_18', loans_to_owners_under_18 FROM kpi
UNION ALL SELECT 'loans_branch_outside_home_district', loans_branch_outside_home_district FROM kpi;
