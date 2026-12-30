# Who Defaults? Credit-Risk Analytics on a Real Bank Database in SQL

**Behavioural warning signs, Weight of Evidence, out-of-time validation and data-quality controls, built in PostgreSQL on 1 million transactions of a Czech retail bank**

Andor Varsanyi · MSc Banking and Finance · ZHAW School of Management and Law

🌐 [See all my projects on my portfolio website](https://andorvarsanyi.github.io)

PostgreSQL 16 · SQL (CTEs, window functions, LATERAL joins, ordered-set aggregates, GROUPING SETS, generated columns, materialized views) · data modelling · data quality · credit risk · WoE/IV · out-of-time validation · Python (export and charts only) · pytest · GitHub Actions

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-336791) ![SQL](https://img.shields.io/badge/SQL-13%20analysis%20queries-blue) ![Tests](https://img.shields.io/badge/tests-pytest-brightgreen) ![Data](https://img.shields.io/badge/data-PKDD'99%20Czech%20bank-orange)

### Quick access

- 🗄 **SQL pipeline:** [`sql/`](sql/): [staging](sql/01_staging.sql) → [schema](sql/02_core_schema.sql) → [cleaning](sql/03_transform.sql) → [indexes](sql/04_indexes.sql) → [analytical layer](sql/05_views.sql) → [16 data-quality checks](sql/06_data_quality.sql)
- 🔎 **13 analysis queries:** [`sql/analysis/`](sql/analysis/), each with a header comment on the business question and the SQL technique
- 📊 **Results:** [`reports/tables/`](reports/tables/) (one CSV per query) · [`reports/figures/`](reports/figures/) (10 charts) · [`reports/results.json`](reports/results.json)
- ⚡ **Performance note:** [`docs/query_performance.md`](docs/query_performance.md): one index takes 61,380 look-ups from about 26 minutes to 0.17 seconds
- 🔁 **Reproduce:** [Docker plus five commands](#reproduce)

---

![Headline result](reports/figures/fig01_headline.png)

## Business question

A retail bank grants a consumer loan. It already holds months of transaction history on the applicant's current account. **Does that history, available *before* the grant, show which loans will get into trouble? Would a simple SQL rule have flagged them, and does it still work on loans it was not designed on?**

The data is the PKDD'99 *Financial* dataset: real, anonymised records of a Czech bank, 1993–1998, in 8 related tables (5,369 clients, 4,500 accounts, 1,056,320 transactions, 682 loans). The target is the loan status at the end of 1998. **Troubled** means B (finished, not repaid) or D (running, in arrears); the rest are A (finished, repaid) or C (running, up to date). All analysis is done in SQL; Python only runs the files, exports results and draws charts.

## Key findings

| 90 days before the grant | Repaid or current (A/C) | Troubled (B/D) |
|---|---|---|
| Loans | 606 | 76 (11.1%) |
| Median *average* end-of-day balance | 42,202 CZK | 25,913 CZK |
| Median *minimum* end-of-day balance | 23,059 CZK | 7,312 CZK |
| Median minimum balance ÷ monthly instalment | 6.1× | 1.2× |
| Had a negative-balance day | 0.0% | 19.7% |
| Holds a card / is on a joint account | 5.9% / 23.9% | 0.0% / 0.0% |

1. **The minimum balance is the strongest single warning sign.** Loans in the lowest fifth of the minimum end-of-day balance were troubled at **37.5%**, against **3.7%** in the highest fifth (IV **1.28**, AUC **0.80**). An IV this high is above Siddiqi's "too good to be true" mark of 0.5, so it was put through the tests in point 2.
2. **It survives out-of-time testing.** A cut-off chosen on 1993–96 loans only (refer if minimum balance < **13,500 CZK**, the KS-optimal point) was applied unchanged to the unseen 1997 vintage. There it reviewed **22.4%** of applications and caught **69.2%** of troubled loans (AUC **0.84**). On finished loans only (A vs B, the fully observed outcome), the AUC is **0.75**.
3. **A negative balance before the grant was decisive in this sample:** **15 of 15** such loans got into trouble (95% Wilson interval 80–100%).
4. **The cut-off is a business trade-off, not one magic number** ([chart](reports/figures/fig09_cutoff_tradeoff.png)). At 13,500 CZK the bank reviews 22.3% of applications, and the troubled rate among the loans it approves automatically falls from 11.1% to 4.3%. Moving from 7,500 to 10,000 CZK adds 30 referrals but catches only 3 more troubled loans, which is worse than random review.
5. **Geography and demographics barely matter.** Unemployment in the borrower's home district (IV 0.03), age and gender carry almost no information, and the regional confidence intervals mostly overlap. What the client *does* with the account matters more than where they live.
6. **Recent vintages look safe only because they are young.** No 1998 loan has finished, so that vintage shows 2.5% troubled. The label is "status at end-1998" (right-censoring), which is why point 2 tests on finished loans and on seasoned vintages.
7. **The data reconciles.** Of 810,268 day-to-day balance links, **94.27%** match exactly and 5.73% differ by 0.10 CZK (rounding). Only **9 material breaks** remain, in 3 accounts. They come in offsetting pairs: one misstated balance, corrected a few days later.

**Recommendation:** use account behaviour, especially the minimum balance relative to the instalment, as scorecard characteristics and as a pre-grant referral trigger. Set the cut-off from review capacity and the cost of a bad loan, and re-validate it on each new vintage. Socio-demographic data adds little here.

<table>
<tr>
<td><img src="reports/figures/fig10_robustness.png" width="100%"><br><sub>The signal on tougher samples: finished loans only, seasoned vintages, out of time</sub></td>
<td><img src="reports/figures/fig09_cutoff_tradeoff.png" width="100%"><br><sub>Choosing the cut-off: share caught vs. referred, with 95% intervals</sub></td>
</tr>
<tr>
<td><img src="reports/figures/fig02_balance_trajectory.png" width="100%"><br><sub>End-of-day balance in the 90 days before the grant, rebuilt in SQL</sub></td>
<td><img src="reports/figures/fig03_feature_ranking.png" width="100%"><br><sub>Information Value and AUC of 24 characteristics, coloured by type of information</sub></td>
</tr>
<tr>
<td><img src="reports/figures/fig04_vintage_status.png" width="100%"><br><sub>Loan status by vintage: the right-censoring trap</sub></td>
<td><img src="reports/figures/fig05_region_risk.png" width="100%"><br><sub>Troubled-loan rate by the borrower's home region, Wilson intervals</sub></td>
</tr>
<tr>
<td><img src="reports/figures/fig06_monthly_trends.png" width="100%"><br><sub>Bank-wide balances, activity, new accounts and new loans, 1993–1998</sub></td>
<td><img src="reports/figures/fig08_balance_reconciliation.png" width="100%"><br><sub>Balance reconciliation of 810,268 day-to-day links</sub></td>
</tr>
<tr>
<td colspan="2"><img src="reports/figures/fig07_product_penetration.png" width="55%"><br><sub>Products ever held, by age band</sub></td>
</tr>
</table>

## Data model

The raw files are Czech-coded, semicolon-separated text. They are loaded into a `staging` schema as plain text, then cleaned into a typed `bank` schema with primary keys, foreign keys and CHECK constraints:

```mermaid
erDiagram
    DISTRICT ||--o{ CLIENT : "home of"
    DISTRICT ||--o{ ACCOUNT : "branch of"
    CLIENT ||--o{ DISPOSITION : has
    ACCOUNT ||--o{ DISPOSITION : "operated by"
    DISPOSITION ||--o{ CARD : "issued to"
    ACCOUNT ||--o| LOAN : "max one"
    ACCOUNT ||--o{ PERMANENT_ORDER : pays
    ACCOUNT ||--o{ TRANSACTION : books
    LOAN {
        int loan_id PK
        int account_id FK "UNIQUE"
        date granted_date
        numeric amount "instalment x months"
        char status "A B C D"
        bool is_default "GENERATED"
    }
    TRANSACTION {
        int trans_id PK
        int account_id FK
        date trans_date
        text direction "credit or debit"
        numeric amount
        numeric balance_after
        numeric signed_amount "GENERATED"
    }
    CLIENT {
        int client_id PK
        int district_id FK "home"
        char gender "decoded"
        date birth_date "decoded"
    }
```

Cleaning done in SQL ([`03_transform.sql`](sql/03_transform.sql)):
- `YYMMDD` integers become dates.
- Every Czech code is mapped explicitly (`PRIJEM` → credit, `SIPO` → household payment, …), so an unknown code fails the load instead of slipping through.
- The bank's own fees, which the source books as "cash withdrawals", are relabelled `bank fee`.
- Gender and birth date are decoded from the Czech birth number (women have 50 added to the month).
- `?` placeholders and blank strings become `NULL`.
- A partial unique index enforces *one owner per account*.

## How the analysis avoids common pitfalls

* **Intra-day order.** Bookings carry no time stamp, and `trans_id` is *not* chronological: taking the highest `trans_id` as the day's last booking gives the wrong closing balance on 171,612 account-days. `mv_account_day_balance` rebuilds the order from the data itself. Each booking starts from the balance the previous one ended at, so the closing balance is the end of that chain. This resolves 99.7% of days directly, and all but 9 of the rest from the previous day's close.
- **No look-ahead.** Behavioural features use only bookings strictly *before* the grant date, over the same 90-day window for every loan (the shortest account history is 102 days); a data-quality check enforces it. Every characteristic is tagged by information type. *Loan terms* are set at origination. *Borrower* attributes (joint account, gender) have no effective date. *District* figures are a 1995/96 snapshot that did not yet exist for 1993–95 loans.
- **Two districts.** The account's branch district and the client's home district differ for 60 of the 682 loans; the socio-economic analysis uses the home district.
- **WoE done properly.** Quintile bins use `width_bucket` on distinct percentiles, so tied values stay together. Smoothing adds 0.5 to every cell *and* 0.5·K to the totals, so the distributions still sum to 1 (checked in CI). Bins under 5% of loans are flagged.
- **Honest curves and uncertainty.** Capture curves step over groups of tied values, because a bank cannot review half of a group it cannot tell apart. Rates carry Wilson intervals.

## SQL highlights

**1. Rebuilding the closing balance from the balance chain** ([`05_views.sql`](sql/05_views.sql)). Bookings within a day have no time stamp, so the order is reconstructed instead of assumed:
```sql
chain_end AS (               -- a balance_after that no other booking of the day starts from
    SELECT r.account_id, r.trans_date, r.balance_after
    FROM r
    WHERE NOT EXISTS (SELECT 1 FROM r r2
                      WHERE r2.account_id = r.account_id AND r2.trans_date = r.trans_date
                        AND r2.trans_id <> r.trans_id AND r2.balance_before = r.balance_after))
```

**2. As-of look-ups: a daily balance series in 0.17 s** with an Index Only Scan ([performance note](docs/query_performance.md)):
```sql
FROM loan l
CROSS JOIN LATERAL (SELECT l.granted_date - k AS day FROM generate_series(1, 90) AS k) AS cal
LEFT JOIN LATERAL (
    SELECT d.closing_balance FROM mv_account_day_balance d
    WHERE d.account_id = l.account_id AND d.day <= cal.day
    ORDER BY d.day DESC
    LIMIT 1
) b ON TRUE
```

**3. Weight of Evidence for every feature in one query, with normalised smoothing** (`v_woe_bins`):
```sql
(b.n - b.bad + 0.5) / (k.total_good + 0.5 * k.n_bins) AS pct_good,
(b.bad + 0.5)       / (k.total_bad  + 0.5 * k.n_bins) AS pct_bad
...
ln(pct_good / pct_bad) AS woe
```

**4. Out-of-time validation in SQL** ([`q13`](sql/analysis/q13_robustness_out_of_time.sql)). The cut-off is chosen on the development sample by maximising KS, then applied unchanged to the 1997 vintage:
```sql
SELECT DISTINCT ON (1) 1 AS k, t AS threshold
FROM generate_series(0, 60000, 500) t
CROSS JOIN LATERAL (
    SELECT avg((min_balance_90d < t)::INT) FILTER (WHERE is_default)
         - avg((min_balance_90d < t)::INT) FILTER (WHERE NOT is_default) AS ks
    FROM samples WHERE sample = 'development 1993-1996') e
ORDER BY 1, e.ks DESC, t
```

Also used:
- AUC via the Mann–Whitney rank-sum identity, with average ranks for ties
- Wilson intervals in a SQL function
- `FILTER` aggregates and `percentile_cont`
- `GROUPING SETS` subtotals
- `LAG` for marginal default rates and year-on-year growth
- `GENERATED … STORED` columns and partial unique indexes
- a calendar materialized view that carries balances forward through quiet months

## The 13 analysis queries

| # | Question | Main techniques |
|---|---|---|
| [q01](sql/analysis/q01_portfolio_overview.sql) | Portfolio KPIs | scalar subqueries, `UNION ALL` into a tidy table |
| [q02](sql/analysis/q02_vintage_and_status.sql) | Status by vintage | `FILTER`, window functions over grouped data |
| [q03](sql/analysis/q03_region_risk.sql) | Does the home region matter? | Wilson interval in SQL, `LATERAL` |
| [q04](sql/analysis/q04_pre_loan_behaviour.sql) | Troubled vs. other loans before the grant | `percentile_cont`, unpivot with `LATERAL VALUES` |
| [q05](sql/analysis/q05_woe_bins.sql) | WoE per coarse class | `width_bucket` on distinct percentiles |
| [q06](sql/analysis/q06_feature_ranking.sql) | Which characteristics matter? (IV and AUC) | rank-sum AUC, named `WINDOW` |
| [q07](sql/analysis/q07_capture_curve.sql) | Capture curves | tie groups, running `SUM` |
| [q08](sql/analysis/q08_referral_rule.sql) | Cut-off trade-off and confusion matrix | `generate_series` grid, Wilson function, `LAG` |
| [q09](sql/analysis/q09_balance_trajectory.sql) | Daily balance path before the grant | materialized view, percentiles |
| [q10](sql/analysis/q10_balance_reconciliation.sql) | Do balances reconcile? | `LAG`, percentiles |
| [q11](sql/analysis/q11_monthly_trends.sql) | Bank-wide monthly trends | calendar view, `LAG(12)` |
| [q12](sql/analysis/q12_customer_segments.sql) | Who holds which product? | `GROUPING SETS`, `EXISTS` |
| [q13](sql/analysis/q13_robustness_out_of_time.sql) | Finished loans, seasoned vintages, out of time | sample membership, KS cut-off, `DISTINCT ON` |

## Data quality

[`06_data_quality.sql`](sql/06_data_quality.sql) runs 16 automated checks in CI:
- completeness: staging vs. clean row counts
- code mapping for transactions and standing orders
- cross-table rules: an owner for every account, loans granted after account opening, instalment × duration = amount
- every account-day satisfies opening + net = closing
- the trans_id fallback is used on < 0.01% of days
- no balance history on or after the grant date
- the smoothed WoE distributions sum to 1

Findings in the data worth knowing:
- **30 loans** went to account owners aged 13–17 at the grant date.
- **0 of 145 joint-account loans** are troubled. A pattern this clean is more likely a feature of how the dataset was built than a lending rule, so it is reported, not relied on.
- Owners aged 65+ hold no loans.
- No accounts were opened in 1998.
- Total balances drop every January.

The checks caught two real bugs during development:
- **Time zones.** A daily calendar built with `generate_series` over dates silently became time-zone-aware and lost a day for 74 loans around daylight saving.
- **Reconciliation shortcut.** An early version picked the day's closing balance with `min()` over the chain ends and reported 1,783 balance breaks; almost all were artefacts of that shortcut.

## Limitations

* **Label.** "Troubled" is a status at one date (end-1998), not a Basel 90-days-past-due default over a fixed 12-month horizon (CRR Art. 178). Running loans can still change status. The finished-loan test (A vs B, 234 loans, 31 bad) is the cleanest check, and it is small.
* **Univariate.** IV, AUC and the cut-off rule look at one characteristic at a time. Correlated balance features cannot be added up. A multivariate scorecard with out-of-time validation is the natural next step; it is the subject of my Python project ([credit-pd-scorecard](https://github.com/andorvarsanyi/credit-pd-scorecard)).
* **No costs.** The cut-off analysis shows the trade-off; choosing the point needs the bank's review cost and loss given default. "Amount" is total contractual repayments (instalment × months), not principal.
* **Historic, anonymised data.** One Czech bank in the 1990s; amounts in CZK of that time. Results show the method, not current lending policy.

## Repository structure

```
czech-bank-credit-risk-sql/
├── sql/
│   ├── 01_staging.sql            raw landing tables (TEXT)
│   ├── 02_core_schema.sql        typed schema: PK, FK, CHECK, generated columns
│   ├── 03_transform.sql          cleaning + explicit code mapping (staging -> bank)
│   ├── 04_indexes.sql            composite indexes
│   ├── 05_views.sql              analytical layer: day/month balances, features, WoE
│   ├── 06_data_quality.sql       16 automated checks (run in CI)
│   └── analysis/q01..q13_*.sql   the business questions
├── scripts/
│   ├── download_data.py          fetch the 8 raw files (SHA-256 verified)
│   ├── build_db.py               build the database from scratch (~20 s)
│   └── run_analysis.py           run q01-q13 -> CSV tables, charts, results.json
├── reports/tables/  reports/figures/  reports/results.json
├── docs/query_performance.md     EXPLAIN ANALYZE before/after indexing
├── tests/test_data_quality.py    DQ checks, constraints, method unit tests, README check
├── docker-compose.yml            PostgreSQL 16
└── .github/workflows/ci.yml      build + checks + tests on every push
```

## Reproduce

```bash
git clone https://github.com/andorvarsanyi/czech-bank-credit-risk-sql.git
cd czech-bank-credit-risk-sql
docker compose up -d                       # PostgreSQL 16 on localhost:5432
pip install -r requirements.txt
python scripts/download_data.py            # 8 files, ~70 MB, checksums verified
python scripts/build_db.py                 # staging -> clean schema -> analytical layer
python scripts/run_analysis.py             # all 13 queries, tables, charts
pytest -q
```

To use your own PostgreSQL server instead of Docker, set `DATABASE_URL`, e.g. `export DATABASE_URL=postgresql://user:password@localhost:5432/bank`. Each `.sql` file also runs on its own in psql, DBeaver or pgAdmin (`sql/analysis/*` after the build).

## Data and references

* **Data:** PKDD'99 Discovery Challenge *Financial* dataset ("Berka dataset"): real, anonymised data of a Czech bank, released for research. The original challenge site is offline; the files come from a public GitHub mirror (`ldaniel/R_Bank_Berka`, pinned commit) with SHA-256 checks. The MIT licence below covers this repository's code only, not the data. See [`data/README.md`](data/README.md).
* Berka, P., & Sochorová, M. (1999). *Guide to the Financial Data Set.* PKDD'99 Discovery Challenge, Prague. [Archived copy](https://web.archive.org/web/20180506035658/http://lisp.vse.cz/pkdd99/Challenge/berka.htm).
* Motl, J., & Schulte, O. (2015). *The CTU Prague Relational Learning Repository.* arXiv:1511.03086.
* Khandani, A. E., Kim, A. J., & Lo, A. W. (2010). Consumer credit-risk models via machine-learning algorithms. *Journal of Banking & Finance*, 34(11), 2767–2787. doi:10.1016/j.jbankfin.2010.06.001. The precedent for forecasting delinquency from bank transaction data (a different bank, period and method).
* Siddiqi, N. (2017). *Intelligent Credit Scoring: Building and Implementing Better Credit Risk Scorecards* (2nd ed.). Wiley. Coarse classing, WoE and IV conventions.
* Thomas, L. C., Crook, J. N., & Edelman, D. B. (2017). *Credit Scoring and Its Applications* (2nd ed.). SIAM. Behavioural scoring.
* Hanley, J. A., & McNeil, B. J. (1982). The meaning and use of the area under a ROC curve. *Radiology*, 143(1), 29–36. The AUC / Mann–Whitney identity.
* Wilson, E. B. (1927). Probable inference, the law of succession, and statistical inference. *Journal of the American Statistical Association*, 22(158), 209–212.
* Brown, L. D., Cai, T. T., & DasGupta, A. (2001). Interval estimation for a binomial proportion. *Statistical Science*, 16(2), 101–133. Why Wilson intervals suit small samples.

## Author

**Andor Varsanyi** · Banking and Finance MSc · School of Management and Law, ZHAW Zurich University of Applied Sciences

Code: MIT license.
