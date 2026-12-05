/* =====================================================================
   03_transform.sql — staging (raw text) -> bank (clean, typed)
   ---------------------------------------------------------------------
   Every cleaning rule lives here, in one place:
     * dates stored as YYMMDD integers   -> DATE (all are 19xx)
     * Czech code values                 -> English labels
     * birth_number YYMMDD / YY(MM+50)DD -> gender + birth_date
     * '?' placeholders                  -> NULL
     * blank strings ('' and ' ')        -> NULL
   ===================================================================== */
SET search_path = bank;

-- Small reusable helpers -------------------------------------------------
CREATE OR REPLACE FUNCTION bank.parse_yymmdd(raw TEXT)
RETURNS DATE
LANGUAGE sql IMMUTABLE STRICT AS $$
    -- '930705' -> 1993-07-05 ; card dates look like '931107 00:00:00'
    SELECT to_date('19' || left(trim(raw), 6), 'YYYYMMDD')
$$;

CREATE OR REPLACE FUNCTION bank.null_if_blank(raw TEXT)
RETURNS TEXT
LANGUAGE sql IMMUTABLE AS $$
    SELECT NULLIF(trim(raw), '')
$$;

-- district ---------------------------------------------------------------
INSERT INTO district
SELECT a1::SMALLINT,
       a2,
       a3,
       a4::INTEGER,
       a5::SMALLINT, a6::SMALLINT, a7::SMALLINT, a8::SMALLINT,
       a9::SMALLINT,
       a10::NUMERIC,
       a11::INTEGER,
       NULLIF(a12, '?')::NUMERIC,       -- district 69 (Jesenik) has no 1995 figure
       a13::NUMERIC,
       a14::SMALLINT,
       NULLIF(a15, '?')::INTEGER,
       a16::INTEGER
FROM staging.district;

-- client: decode the birth number -------------------------------------------
-- Czech birth numbers encode YYMMDD; for women 50 is added to the month.
INSERT INTO client (client_id, gender, birth_date, district_id)
SELECT client_id::INTEGER,
       CASE WHEN mm > 50 THEN 'F' ELSE 'M' END                      AS gender,
       make_date(1900 + yy, CASE WHEN mm > 50 THEN mm - 50 ELSE mm END, dd) AS birth_date,
       district_id::SMALLINT
FROM (
    SELECT client_id, district_id,
           substr(birth_number, 1, 2)::INT AS yy,
           substr(birth_number, 3, 2)::INT AS mm,
           substr(birth_number, 5, 2)::INT AS dd
    FROM staging.client
) s;

-- account ----------------------------------------------------------------
INSERT INTO account
SELECT account_id::INTEGER,
       district_id::SMALLINT,
       CASE frequency
            WHEN 'POPLATEK MESICNE'   THEN 'monthly'
            WHEN 'POPLATEK TYDNE'     THEN 'weekly'
            WHEN 'POPLATEK PO OBRATU' THEN 'after transaction'
       END,
       bank.parse_yymmdd(date)
FROM staging.account;

-- disposition / card -------------------------------------------------------
INSERT INTO disposition
SELECT disp_id::INTEGER, client_id::INTEGER, account_id::INTEGER, type
FROM staging.disp;

INSERT INTO card
SELECT card_id::INTEGER, disp_id::INTEGER, type, bank.parse_yymmdd(issued)
FROM staging.card;

-- loan -------------------------------------------------------------------
INSERT INTO loan (loan_id, account_id, granted_date, amount, duration_months,
                  monthly_payment, status)
SELECT loan_id::INTEGER, account_id::INTEGER, bank.parse_yymmdd(date),
       amount::NUMERIC, duration::SMALLINT, payments::NUMERIC, status
FROM staging.loan;

-- permanent orders: translate the purpose code (k_symbol) --------------------
INSERT INTO permanent_order
SELECT order_id::INTEGER,
       account_id::INTEGER,
       bank_to,
       account_to,
       amount::NUMERIC,
       CASE bank.null_if_blank(k_symbol)
            WHEN 'SIPO'     THEN 'household'
            WHEN 'POJISTNE' THEN 'insurance'
            WHEN 'LEASING'  THEN 'leasing'
            WHEN 'UVER'     THEN 'loan payment'
       END
FROM staging."order";

-- transactions -------------------------------------------------------------
-- type 'VYBER' (cash withdrawal) is a debit, just like 'VYDAJ'. Every code is
-- mapped explicitly: an unknown code becomes NULL, which the NOT NULL
-- constraint on direction rejects, so new codes cannot slip through silently.
-- The bank books its own fees (statement fee, penalty interest) with operation
-- 'VYBER' (cash withdrawal); they are relabelled 'bank fee' so that cash
-- withdrawals measure client behaviour only.
INSERT INTO transaction (trans_id, account_id, trans_date, direction, operation,
                         amount, balance_after, purpose, partner_bank, partner_account)
SELECT trans_id::INTEGER,
       account_id::INTEGER,
       bank.parse_yymmdd(date),
       CASE type WHEN 'PRIJEM' THEN 'credit' WHEN 'VYDAJ' THEN 'debit' WHEN 'VYBER' THEN 'debit' END,
       CASE WHEN bank.null_if_blank(k_symbol) IN ('SLUZBY', 'SANKC. UROK') THEN 'bank fee'
       ELSE CASE bank.null_if_blank(operation)
            WHEN 'VKLAD'          THEN 'cash deposit'
            WHEN 'PREVOD Z UCTU'  THEN 'transfer in'
            WHEN 'VYBER'          THEN 'cash withdrawal'
            WHEN 'PREVOD NA UCET' THEN 'transfer out'
            WHEN 'VYBER KARTOU'   THEN 'card withdrawal'
            ELSE CASE WHEN bank.null_if_blank(k_symbol) = 'UROK' THEN 'interest' END
       END END,
       amount::NUMERIC,
       balance::NUMERIC,
       CASE bank.null_if_blank(k_symbol)
            WHEN 'POJISTNE'    THEN 'insurance'
            WHEN 'SLUZBY'      THEN 'statement fee'
            WHEN 'UROK'        THEN 'interest credited'
            WHEN 'SANKC. UROK' THEN 'penalty interest'
            WHEN 'SIPO'        THEN 'household'
            WHEN 'DUCHOD'      THEN 'pension'
            WHEN 'UVER'        THEN 'loan payment'
       END,
       bank.null_if_blank(bank),
       bank.null_if_blank(account)
FROM staging.trans;

ANALYZE;   -- refresh planner statistics after the bulk load
