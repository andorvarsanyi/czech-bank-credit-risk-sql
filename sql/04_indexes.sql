/* =====================================================================
   04_indexes.sql
   ---------------------------------------------------------------------
   PostgreSQL indexes primary keys automatically, but NOT foreign keys.
   The feature queries ask "all transactions of account X between date A
   and date B", so the key index is the composite (account_id, trans_date).
   The daily-balance as-of lookups use ix_adb_account_day on
   mv_account_day_balance (created in 05_views.sql); see
   docs/query_performance.md for the EXPLAIN ANALYZE before/after.
   ===================================================================== */
SET search_path = bank;

CREATE INDEX IF NOT EXISTS ix_trans_account_date
    ON transaction (account_id, trans_date)
    INCLUDE (amount, direction, operation, purpose);

CREATE INDEX IF NOT EXISTS ix_disp_account   ON disposition (account_id);
CREATE INDEX IF NOT EXISTS ix_disp_client    ON disposition (client_id);
CREATE INDEX IF NOT EXISTS ix_card_disp      ON card (disp_id);
CREATE INDEX IF NOT EXISTS ix_order_account  ON permanent_order (account_id);
CREATE INDEX IF NOT EXISTS ix_client_district ON client (district_id);
CREATE INDEX IF NOT EXISTS ix_account_district ON account (district_id);

ANALYZE;
