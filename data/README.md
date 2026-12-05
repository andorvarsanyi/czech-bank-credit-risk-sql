# Data

**PKDD'99 Discovery Challenge – *Financial* dataset** (the "Berka dataset"), prepared by
Petr Berka and Marta Sochorová: real, anonymised data of a Czech bank, January 1993 to
December 1998. It is one of the few public datasets of a bank with linked clients,
accounts, transactions and loans.

`python scripts/download_data.py` downloads the 8 files from a public GitHub mirror
(`ldaniel/R_Bank_Berka`, pinned commit) and checks each against a SHA-256 hash. The raw
files are not committed to this repository.

| File | Table | Rows | Content |
|---|---|---:|---|
| `district.asc` | district | 77 | district demographics (columns `A1`–`A16`) |
| `account.asc` | account | 4,500 | account, **branch** district, statement frequency, opening date |
| `client.asc` | client | 5,369 | client, birth number (encodes gender), **home** district |
| `disp.asc` | disposition | 5,369 | client ↔ account, role OWNER / DISPONENT |
| `card.asc` | card | 892 | card type (junior / classic / gold), issue date |
| `loan.asc` | loan | 682 | amount, duration, monthly payment, status A–D |
| `order.asc` | permanent_order | 6,471 | standing orders |
| `trans.asc` | transaction | 1,056,320 | bookings with balance after each booking |

## Code translations (applied in `sql/03_transform.sql`)

| Source | Value | Meaning |
|---|---|---|
| account.frequency | POPLATEK MESICNE / TYDNE / PO OBRATU | monthly / weekly statement / after transaction |
| trans.type | PRIJEM / VYDAJ / VYBER | credit / debit / debit (cash withdrawal) |
| trans.operation | VKLAD | cash deposit |
| | PREVOD Z UCTU / PREVOD NA UCET | transfer in / transfer out |
| | VYBER / VYBER KARTOU | cash withdrawal / card withdrawal |
| trans.k_symbol, order.k_symbol | SIPO | household payment |
| | POJISTNE / SLUZBY / UVER / DUCHOD / LEASING | insurance / statement fee / loan payment / pension / leasing |
| | UROK / SANKC. UROK | interest credited / penalty interest (negative balance) |
| loan.status | A / B / C / D | finished, repaid / finished, unpaid / running, OK / running, in arrears |
| client.birth_number | YYMMDD; women YY(MM+50)DD | gender and birth date |

Observations:
* `district.A12` (unemployment 1995) and `A15` (crimes 1995) contain `?` for district 69
  (Jeseník), loaded as NULL.
* In `loan`, `amount` = `payments` × `duration` for every loan, so `amount` is the total of
  contractual repayments, not the principal.
* The bank books its own fees (`SLUZBY` statement fee, `SANKC. UROK` penalty interest) with
  operation `VYBER` (cash withdrawal). They are relabelled `bank fee` so that cash
  withdrawals measure client behaviour.
* Bookings carry a date but no time, and `trans_id` is not chronological within a day; the
  day's closing balance is rebuilt from the balance chain (`sql/05_views.sql`).
* `account.district_id` is the branch and `client.district_id` the client's home; they differ
  for 60 of the 682 loans.
* 30 loans were granted to account owners aged 13–17; no loans to owners aged 65+; none of the
  145 loans on joint accounts is troubled; no accounts were opened in 1998.
* `disposition` and `permanent_order` have no start dates, so it cannot be shown that a second
  account holder or a standing order existed before a loan was granted.

Licence: the dataset was released for research with the PKDD'99 Discovery Challenge; no formal
licence is attached. This repository's MIT licence covers the code only.
