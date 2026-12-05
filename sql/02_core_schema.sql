/* =====================================================================
   02_core_schema.sql — the cleaned, typed relational model
   ---------------------------------------------------------------------
   Design choices
   * English names for tables, columns and code values.
   * Primary keys, foreign keys and CHECK constraints document the
     business rules AND make the database reject bad data.
   * Money is NUMERIC(14,2) (exact), never FLOAT.
   * Derived flags (is_default, signed_amount) are GENERATED columns,
     so they can never drift out of sync with the source columns.
   Currency: Czech koruna (CZK). Period covered: 1993-01-01 to 1998-12-31.
   ===================================================================== */

DROP SCHEMA IF EXISTS bank CASCADE;
CREATE SCHEMA bank;
SET search_path = bank;

-- ---------------------------------------------------------------------
-- district: 77 Czech districts with 1995/96 socio-economic indicators
-- ---------------------------------------------------------------------
CREATE TABLE district (
    district_id              SMALLINT PRIMARY KEY,
    district_name            TEXT     NOT NULL,
    region                   TEXT     NOT NULL,
    inhabitants              INTEGER  NOT NULL CHECK (inhabitants > 0),
    n_municipalities_lt500   SMALLINT NOT NULL,
    n_municipalities_500_2k  SMALLINT NOT NULL,
    n_municipalities_2k_10k  SMALLINT NOT NULL,
    n_municipalities_gt10k   SMALLINT NOT NULL,
    n_cities                 SMALLINT NOT NULL,
    urban_ratio_pct          NUMERIC(5,1) NOT NULL CHECK (urban_ratio_pct BETWEEN 0 AND 100),
    avg_salary_czk           INTEGER  NOT NULL,
    unemployment_95_pct      NUMERIC(5,2),          -- NULL for one district ('?' in source)
    unemployment_96_pct      NUMERIC(5,2) NOT NULL,
    entrepreneurs_per_1000   SMALLINT NOT NULL,
    crimes_95                INTEGER,               -- NULL for one district ('?' in source)
    crimes_96                INTEGER  NOT NULL
);

-- ---------------------------------------------------------------------
-- client: gender and birth date are DECODED from the Czech birth number
-- ---------------------------------------------------------------------
CREATE TABLE client (
    client_id    INTEGER  PRIMARY KEY,
    gender       CHAR(1)  NOT NULL CHECK (gender IN ('F', 'M')),
    birth_date   DATE     NOT NULL,
    district_id  SMALLINT NOT NULL REFERENCES district
);

-- ---------------------------------------------------------------------
-- account
-- ---------------------------------------------------------------------
CREATE TABLE account (
    account_id           INTEGER  PRIMARY KEY,
    district_id          SMALLINT NOT NULL REFERENCES district,   -- branch location
    statement_frequency  TEXT     NOT NULL
        CHECK (statement_frequency IN ('monthly', 'weekly', 'after transaction')),
    opened_date          DATE     NOT NULL
);

-- ---------------------------------------------------------------------
-- disposition: who may operate which account (many-to-many bridge)
-- ---------------------------------------------------------------------
CREATE TABLE disposition (
    disp_id     INTEGER PRIMARY KEY,
    client_id   INTEGER NOT NULL REFERENCES client,
    account_id  INTEGER NOT NULL REFERENCES account,
    role        TEXT    NOT NULL CHECK (role IN ('OWNER', 'DISPONENT')),
    UNIQUE (client_id, account_id)
);
-- business rule: exactly one owner per account (partial unique index)
CREATE UNIQUE INDEX one_owner_per_account ON disposition (account_id) WHERE role = 'OWNER';

-- ---------------------------------------------------------------------
-- card: credit cards are issued to a disposition (client x account)
-- ---------------------------------------------------------------------
CREATE TABLE card (
    card_id      INTEGER PRIMARY KEY,
    disp_id      INTEGER NOT NULL REFERENCES disposition,
    card_type    TEXT    NOT NULL CHECK (card_type IN ('junior', 'classic', 'gold')),
    issued_date  DATE    NOT NULL
);

-- ---------------------------------------------------------------------
-- loan: at most one loan per account
-- status A = finished, repaid       B = finished, NOT repaid
--        C = running, up to date    D = running, client in arrears
-- ---------------------------------------------------------------------
CREATE TABLE loan (
    loan_id          INTEGER  PRIMARY KEY,
    account_id       INTEGER  NOT NULL UNIQUE REFERENCES account,
    granted_date     DATE     NOT NULL,
    amount           NUMERIC(14,2) NOT NULL CHECK (amount > 0),
    duration_months  SMALLINT NOT NULL CHECK (duration_months IN (12, 24, 36, 48, 60)),
    monthly_payment  NUMERIC(14,2) NOT NULL CHECK (monthly_payment > 0),
    status           CHAR(1)  NOT NULL CHECK (status IN ('A', 'B', 'C', 'D')),
    is_finished      BOOLEAN  GENERATED ALWAYS AS (status IN ('A', 'B')) STORED,
    is_default       BOOLEAN  GENERATED ALWAYS AS (status IN ('B', 'D')) STORED
);

-- ---------------------------------------------------------------------
-- permanent_order: standing orders (direct debits) from an account
-- ---------------------------------------------------------------------
CREATE TABLE permanent_order (
    order_id           INTEGER PRIMARY KEY,
    account_id         INTEGER NOT NULL REFERENCES account,
    recipient_bank     CHAR(2) NOT NULL,
    recipient_account  TEXT    NOT NULL,
    amount             NUMERIC(14,2) NOT NULL CHECK (amount > 0),
    purpose            TEXT    -- household, insurance, leasing, loan payment, or NULL
);

-- ---------------------------------------------------------------------
-- transaction: ~1.06 million account movements
-- ---------------------------------------------------------------------
CREATE TABLE transaction (
    trans_id         INTEGER PRIMARY KEY,
    account_id       INTEGER NOT NULL REFERENCES account,
    trans_date       DATE    NOT NULL,
    direction        TEXT    NOT NULL CHECK (direction IN ('credit', 'debit')),
    operation        TEXT,          -- cash deposit, cash withdrawal, card withdrawal, ...
    amount           NUMERIC(14,2) NOT NULL CHECK (amount >= 0),
    balance_after    NUMERIC(14,2) NOT NULL,
    purpose          TEXT,          -- household, pension, loan payment, interest, ...
    partner_bank     CHAR(2),
    partner_account  TEXT,
    signed_amount    NUMERIC(14,2) GENERATED ALWAYS AS
                     (CASE WHEN direction = 'credit' THEN amount ELSE -amount END) STORED
);

COMMENT ON TABLE  transaction               IS 'Account movements 1993-1998, one row per booking';
COMMENT ON COLUMN transaction.balance_after IS 'Account balance after the booking (CZK)';
COMMENT ON COLUMN loan.is_default           IS 'TRUE for status B (finished, unpaid) or D (running, in arrears)';
COMMENT ON COLUMN client.birth_date         IS 'Decoded from birth_number YYMMDD; women have month + 50';
