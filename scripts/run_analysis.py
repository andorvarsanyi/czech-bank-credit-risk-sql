"""
Run every query in sql/analysis/, save each result as a CSV in
reports/tables/, draw the figures in reports/figures/ and write the
headline numbers to reports/results.json (the tests check the README
against this file).

    python scripts/run_analysis.py

All analysis happens in SQL; Python only exports results and draws charts.
"""
from __future__ import annotations

import json

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.ticker as mtick
import pandas as pd

from common import FIGURES, ROOT, SQL_DIR, TABLES, connect, query_df

# ---- chart style (validated categorical palette, recessive axes) ----------
BLUE, ORANGE, AQUA, YELLOW = "#257de0", "#f47230", "#00b894", "#f2a600"
LIGHT_BLUE = "#9dc8f7"
INK, INK2, GRID = "#191919", "#666666", "#e6e6e6"
plt.rcParams.update({
    "font.family": "DejaVu Sans", "font.size": 10,
    "axes.edgecolor": GRID, "axes.labelcolor": INK2, "axes.titlesize": 11.5,
    "axes.titleweight": "bold", "axes.titlecolor": INK, "axes.titlelocation": "left",
    "axes.spines.top": False, "axes.spines.right": False,
    "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.8,
    "xtick.color": INK2, "ytick.color": INK2, "legend.frameon": False,
    "figure.dpi": 110, "savefig.dpi": 160, "savefig.bbox": "tight",
})


def save(fig, name: str) -> None:
    fig.savefig(FIGURES / name, facecolor="white")
    plt.close(fig)
    print(f"  figure  {name}")


def run_queries(conn) -> dict:
    TABLES.mkdir(parents=True, exist_ok=True)
    out = {}
    for path in sorted((SQL_DIR / "analysis").glob("q*.sql")):
        df = query_df(conn, path.read_text(encoding="utf-8"))
        df.to_csv(TABLES / f"{path.stem}.csv", index=False)
        out[path.stem] = df
        print(f"  table   {path.stem}.csv ({len(df)} rows)")
    return out


# ---- figures ----------------------------------------------------------------
LABELS = {
    "min_balance_90d": "Minimum balance, 90 days", "min_balance_to_payment": "Minimum balance / instalment",
    "any_negative_day": "Any negative-balance day", "balance_to_payment": "Average balance / instalment",
    "cash_withdrawal_share": "Cash withdrawals / client debits", "is_joint_account": "Joint account",
    "any_penalty_interest": "Penalty interest charged", "avg_balance_90d": "Average balance, 90 days",
    "payment_to_inflow": "Instalment / monthly inflow", "monthly_payment": "Monthly instalment",
    "loan_amount": "Loan amount", "monthly_inflow": "Monthly inflow", "n_trans_90d": "Number of bookings",
    "monthly_outflow": "Monthly outflow", "had_card": "Holds a card", "account_age_days": "Account age",
    "balance_change_90d": "Balance trend (last vs first 30 days)", "home_unemployment_96": "Home district unemployment",
    "statement_frequency": "Statement frequency", "owner_age": "Owner age", "sd_balance_90d": "Balance volatility",
    "duration_months": "Loan duration", "home_avg_salary": "Home district salary", "owner_gender": "Owner gender",
}
GROUP_COLORS = {"behaviour": BLUE, "loan terms": ORANGE, "borrower": AQUA, "district": YELLOW}


def portfolio_rate(t) -> float:
    return float(t["q01_portfolio_overview"].set_index("metric").loc["default_rate_pct", "value"])


def dev_cutoff(t) -> dict:
    r = t["q13_robustness_out_of_time"].set_index("sample")
    oot = r.loc["out-of-time 1997"]
    return {"threshold": int(oot.dev_threshold_czk), "oot_referred": float(oot.pct_referred_dev_cutoff),
            "oot_caught": float(oot.pct_caught_dev_cutoff), "oot_auc": float(oot.auc_min_balance)}


def fig_headline(t: dict) -> None:
    bins = t["q05_woe_bins"].query("feature == 'min_balance_90d'").sort_values("bin")
    curves = t["q07_capture_curve"]
    rule = t["q08_referral_rule"].set_index("threshold_czk")
    cut = dev_cutoff(t)
    avg = portfolio_rate(t)

    fig, (a, b) = plt.subplots(1, 2, figsize=(12.5, 4.6), gridspec_kw={"width_ratios": [1, 1.1]})
    fig.suptitle("A low balance before the loan is the clearest warning sign, and it holds out of time",
                 x=0.01, ha="left", fontsize=13.5, fontweight="bold", color=INK, y=1.02)
    labels = []
    for lab in bins.bin_label:
        lo, hi = [float(x.replace(",", "")) for x in lab.split(" to ")]
        labels.append(f"{lo/1000:,.0f}k to\n{hi/1000:,.0f}k")
    bars = a.bar(labels, bins.default_rate_pct, color=BLUE, width=0.62, zorder=3)
    bars[0].set_color(ORANGE)
    for r, v, n, bad in zip(bars, bins.default_rate_pct, bins.n, bins.bad):
        a.text(r.get_x() + r.get_width() / 2, v + 0.8, f"{v:.1f}%\n{bad} of {n}", ha="center",
               color=INK, fontsize=9)
    a.set_title("Troubled-loan rate by minimum end-of-day balance (CZK),\n90 days before the grant, quintiles",
                fontsize=10.5)
    a.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    a.set_ylim(0, bins.default_rate_pct.max() * 1.3)
    a.grid(axis="x", visible=False)
    a.axhline(avg, color=INK2, lw=1, ls="--", zorder=2)
    a.text(4.45, avg + 0.9, f"portfolio {avg:.1f}%", ha="right", color=INK2, fontsize=9)

    b.plot([0, 100], [0, 100], color=INK2, lw=1, ls="--", label="random order")
    for feat, color, lab in (("min_balance_90d", BLUE, "minimum balance"),
                             ("min_balance_to_payment", AQUA, "minimum balance / instalment")):
        c = curves[curves.feature == feat]
        b.step([0] + list(c.pct_reviewed), [0] + list(c.pct_defaults_caught), where="post",
               color=color, lw=2.2, label=lab)
    pt = rule.loc[cut["threshold"]]
    b.scatter([pt.pct_referred], [pt.pct_defaults_caught], s=60, color=ORANGE, zorder=5,
              edgecolor="white", linewidth=2)
    b.annotate(f"Refer if minimum balance < {cut['threshold']:,} CZK\n"
               f"(cut-off chosen on 1993-96 loans only).\n"
               f"On the unseen 1997 vintage it reviews {cut['oot_referred']:.0f}%\n"
               f"and catches {cut['oot_caught']:.0f}% of troubled loans",
               xy=(pt.pct_referred, pt.pct_defaults_caught), xytext=(30, 30),
               fontsize=9, color=INK, arrowprops=dict(arrowstyle="-", color=INK2, lw=1),
               bbox=dict(fc="white", ec="none", alpha=0.92))
    b.set_title("Capture curve: troubled loans caught vs. applications reviewed", fontsize=10.5)
    b.set_xlabel("applications reviewed (lowest values first)")
    b.set_ylabel("troubled loans caught")
    for ax_ in (b.xaxis, b.yaxis):
        ax_.set_major_formatter(mtick.PercentFormatter(decimals=0))
    b.set_xlim(0, 100), b.set_ylim(0, 102)
    b.legend(loc="lower right")
    fig.tight_layout()
    save(fig, "fig01_headline.png")


def fig_trajectory(t: dict) -> None:
    d = t["q09_balance_trajectory"]
    fig, ax = plt.subplots(figsize=(10, 4.4))
    for outcome, color in (("repaid or current (A/C)", BLUE), ("troubled (B/D)", ORANGE)):
        g = d[d.outcome == outcome].sort_values("day_relative_to_grant")
        x = g.day_relative_to_grant
        ax.fill_between(x, g.p25_balance, g.p75_balance, color=color, alpha=0.16, lw=0)
        ax.plot(x, g.median_balance, color=color, lw=2, label=f"{outcome}, median (n={g.loans.iloc[0]})")
        ax.plot(x, g.p10_balance, color=color, lw=1, ls=":", label=f"{outcome}, 10th percentile")
    ax.axhline(0, color=INK2, lw=1)
    ax.axvline(0, color=INK2, lw=1, ls="--")
    ax.text(-0.8, ax.get_ylim()[1] * 0.92, "loan granted", ha="right", color=INK2, fontsize=9)
    ax.set_title("End-of-day balance in the 90 days before the grant (band: 25th-75th percentile)")
    ax.set_xlabel("days relative to the grant date")
    ax.yaxis.set_major_formatter(mtick.FuncFormatter(lambda v, _: f"{v/1000:.0f}k CZK"))
    ax.set_xlim(-90, 1)
    ax.set_xticks(range(-90, 1, 15))
    ax.legend(loc="upper left")
    save(fig, "fig02_balance_trajectory.png")


def fig_ranking(t: dict) -> None:
    r = t["q06_feature_ranking"].sort_values("information_value").tail(18)
    fig, ax = plt.subplots(figsize=(9.5, 6.2))
    colors = [GROUP_COLORS[g] for g in r.feature_group]
    ax.barh([LABELS.get(f, f) for f in r.feature], r.information_value, color=colors, height=0.62, zorder=3)
    for y, (v, auc) in enumerate(zip(r.information_value, r.auc)):
        lab = f"{v:.2f}" + (f"   AUC {auc:.2f}" if auc == auc else "")
        ax.text(v + 0.015, y, lab, va="center", fontsize=8.5, color=INK)
    for x, lab in ((0.1, "medium"), (0.3, "strong"), (0.5, "suspicious")):
        ax.axvline(x, color=INK2, lw=1, ls="--", zorder=2)
        ax.text(x + 0.01, -1.0, lab, color=INK2, fontsize=8.5)
    handles = [plt.Rectangle((0, 0), 1, 1, color=c, label=g) for g, c in GROUP_COLORS.items()]
    ax.legend(handles=handles, loc="lower right", title="information type", fontsize=9)
    ax.set_title("Univariate Information Value and AUC of each characteristic (pure SQL, all 682 loans)")
    ax.set_xlabel("Information Value (Siddiqi: > 0.5 = check for artefacts before trusting)")
    ax.grid(axis="y", visible=False)
    ax.set_xlim(0, r.information_value.max() * 1.35)
    save(fig, "fig03_feature_ranking.png")


def fig_vintage(t: dict) -> None:
    v = t["q02_vintage_and_status"]
    parts = [("finished_repaid", "A: finished, repaid", BLUE),
             ("running_ok", "C: running, up to date", AQUA),
             ("running_in_arrears", "D: running, in arrears", YELLOW),
             ("finished_unpaid", "B: finished, NOT repaid", ORANGE)]
    fig, ax = plt.subplots(figsize=(9, 4.4))
    bottom = 0
    years = v.vintage_year.astype(str)
    for col, label, color in parts:
        share = 100 * v[col] / v.loans
        ax.bar(years, share, bottom=bottom, color=color, label=label, width=0.62,
               edgecolor="white", linewidth=2, zorder=3)
        bottom = bottom + share
    for i, (dr, n, fin) in enumerate(zip(v.default_rate_pct, v.loans, v.share_finished_pct)):
        ax.text(i, 102, f"troubled {dr:.1f}%\nfinished {fin:.0f}%\nn={n}", ha="center", fontsize=8.2, color=INK)
    ax.set_title("Loan status at end-1998 by vintage: recent loans look safe only because they are young",
                 pad=44)
    ax.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_ylim(0, 118)
    ax.grid(axis="x", visible=False)
    ax.legend(ncol=4, loc="upper left", bbox_to_anchor=(0, 1.17), fontsize=8.5)
    save(fig, "fig04_vintage_status.png")


def fig_region(t: dict) -> None:
    r = t["q03_region_risk"].sort_values("default_rate_pct")
    avg = portfolio_rate(t)
    fig, ax = plt.subplots(figsize=(9, 4.2))
    y = range(len(r))
    ax.hlines(y, r.ci_low_pct, r.ci_high_pct, color=LIGHT_BLUE, lw=3, zorder=2)
    ax.scatter(r.default_rate_pct, y, color=BLUE, s=60, zorder=3, edgecolor="white", linewidth=2)
    ax.set_yticks(list(y), [f"{reg}  (n={n})" for reg, n in zip(r.region, r.loans)])
    ax.axvline(avg, color=INK2, ls="--", lw=1)
    ax.text(avg + 0.3, len(r) - 0.55, f"portfolio {avg:.1f}%", color=INK2, fontsize=8.5)
    ax.xaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_title("Troubled-loan rate by the borrower's home region, with 95% Wilson intervals")
    ax.grid(axis="y", visible=False)
    save(fig, "fig05_region_risk.png")


def fig_trends(t: dict) -> None:
    m = t["q11_monthly_trends"].copy()
    m["month"] = pd.to_datetime(m["month"])
    fig, axes = plt.subplots(4, 1, figsize=(10, 8.6), sharex=True)
    panels = [("total_balance_czk_m", "Total client balances, month-end (CZK million): a drop every January", "line"),
              ("active_accounts", "Active accounts (a booking other than interest or a bank fee)", "line"),
              ("new_accounts", "New accounts per month: none at all in 1998 (the extract's cut-off)", "bar"),
              ("new_loans", "New loans granted per month", "bar")]
    for ax, (col, title, kind) in zip(axes, panels):
        if kind == "bar":
            ax.bar(m.month, m[col], width=pd.Timedelta(days=24), color=BLUE, zorder=3)
        else:
            ax.plot(m.month, m[col], color=BLUE, lw=2)
        ax.set_title(title, fontsize=10.5)
    jan = m[(m.month.dt.month == 1) & (m.month.dt.year > 1993)]
    axes[0].scatter(jan.month, jan.total_balance_czk_m, color=ORANGE, s=25, zorder=4)
    fig.suptitle("Bank-wide activity, 1993-1998", x=0.01, ha="left", fontsize=13, fontweight="bold", color=INK)
    fig.tight_layout()
    save(fig, "fig06_monthly_trends.png")


def fig_segments(t: dict) -> None:
    s = t["q12_customer_segments"].query("gender == 'All' and age_band != 'All ages'")
    fig, ax = plt.subplots(figsize=(9.5, 4.4))
    width = 0.26
    x = range(len(s))
    for i, (col, label, color) in enumerate([("pct_with_loan", "loan", BLUE),
                                             ("pct_with_card", "card", ORANGE),
                                             ("pct_with_standing_order", "standing order", AQUA)]):
        xs = [xi + (i - 1) * (width + 0.02) for xi in x]
        ax.bar(xs, s[col], width=width, color=color, label=label, zorder=3)
        for xx, v in zip(xs, s[col]):
            ax.text(xx, v + 1.2, f"{v:.0f}", ha="center", fontsize=8, color=INK)
    ax.set_xticks(list(x), [f"{a.split(': ')[1]}\n(n={n:,})" for a, n in zip(s.age_band, s.accounts)])
    ax.set_xlabel("account owner's age at end-1998")
    ax.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_title("Products ever held, by age: owners aged 65+ hold no loans and almost no cards")
    ax.legend(ncol=3, loc="upper left")
    ax.set_ylim(0, 115)
    ax.grid(axis="x", visible=False)
    save(fig, "fig07_product_penetration.png")


def fig_reconciliation(t: dict) -> None:
    r = t["q10_balance_reconciliation"]
    colors = [BLUE, YELLOW, ORANGE]
    fig, ax = plt.subplots(figsize=(10, 2.4))
    left = 0
    for (_, row), color in zip(r.iterrows(), colors):
        ax.barh([0], [row.pct_of_links], left=left, color=color, height=0.5, edgecolor="white", linewidth=2)
        left += row.pct_of_links
    ex, ro, ma = r.iloc[0], r.iloc[1], r.iloc[2]
    ax.text(ex.pct_of_links / 2, 0, f"exact match\n{ex.day_links:,} links ({ex.pct_of_links:.2f}%)",
            ha="center", va="center", color="white", fontsize=9.5, fontweight="bold")
    ax.annotate(f"rounding (0.10 CZK)\n{ro.day_links:,} links ({ro.pct_of_links:.2f}%)",
                (ex.pct_of_links + ro.pct_of_links / 2, 0.25), xytext=(78, 1.0), fontsize=9, color=INK,
                arrowprops=dict(arrowstyle="-", color=INK2, lw=1))
    ax.annotate(f"material breaks: {ma.day_links:,} links in {ma.accounts_affected} accounts,\n"
                f"offsetting pairs (+x, then -x)",
                (99.9, -0.25), xytext=(52, -1.25), fontsize=9, color=INK,
                arrowprops=dict(arrowstyle="-", color=INK2, lw=1))
    ax.set_xlim(0, 100), ax.set_ylim(-1.5, 1.5)
    ax.set_yticks([])
    ax.xaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    total = int(r.day_links.sum())
    ax.set_title(f"Balance reconciliation: {total:,} day-to-day links, opening balance vs. previous close")
    ax.grid(visible=False)
    save(fig, "fig08_balance_reconciliation.png")


def fig_tradeoff(t: dict) -> None:
    q = t["q08_referral_rule"]
    q = q[q.threshold_czk <= 30000]
    cut = dev_cutoff(t)
    fig, (a, b) = plt.subplots(1, 2, figsize=(12, 4.2))
    x = q.threshold_czk / 1000
    a.fill_between(x, q.caught_ci_low, q.caught_ci_high, color=BLUE, alpha=0.15, lw=0)
    a.plot(x, q.pct_defaults_caught, color=BLUE, lw=2.2, label="troubled loans caught (95% CI)")
    a.plot(x, q.pct_referred, color=ORANGE, lw=2.2, label="applications referred")
    a.set_title("Share caught vs. share referred, by cut-off", fontsize=10.5)
    a.set_ylabel("% of loans")
    b.fill_between(x, q.auto_ci_low, q.auto_ci_high, color=BLUE, alpha=0.15, lw=0)
    b.plot(x, q.default_rate_auto_approved_pct, color=BLUE, lw=2.2, label="auto-approved group (95% CI)")
    b.axhline(portfolio_rate(t), color=INK2, ls="--", lw=1)
    b.text(29.5, portfolio_rate(t) + 0.3, "no rule", ha="right", color=INK2, fontsize=9)
    b.set_title("Troubled-loan rate among the loans NOT referred", fontsize=10.5)
    b.set_ylim(0, portfolio_rate(t) * 1.4)
    for ax in (a, b):
        ax.axvline(cut["threshold"] / 1000, color=INK2, lw=1, ls=":")
        ax.set_xlabel("cut-off: minimum balance (thousand CZK)")
        ax.yaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
        ax.legend(loc="upper left" if ax is a else "upper right", fontsize=9)
    a.text(cut["threshold"] / 1000 + 0.4, 3, f"{cut['threshold']/1000:.1f}k: chosen\non 1993-96 loans",
           fontsize=8.5, color=INK2)
    fig.suptitle("Choosing the cut-off: every extra referral has a cost, so the trade-off matters more than one number",
                 x=0.01, ha="left", fontsize=12, fontweight="bold", color=INK)
    fig.tight_layout()
    save(fig, "fig09_cutoff_tradeoff.png")


def fig_robustness(t: dict) -> None:
    r = t["q13_robustness_out_of_time"]
    fig, ax = plt.subplots(figsize=(9, 3.6))
    y = range(len(r))[::-1]
    colors = [ORANGE if s.startswith("out-of-time") else BLUE for s in r["sample"]]
    ax.barh(list(y), r.auc_min_balance, color=colors, height=0.6, zorder=3)
    for yy, v, n, b in zip(y, r.auc_min_balance, r.loans, r.troubled):
        ax.text(v + 0.005, yy, f"{v:.3f}   ({b} troubled of {n})", va="center", fontsize=9, color=INK)
    ax.set_yticks(list(y), r["sample"])
    ax.axvline(0.5, color=INK2, ls="--", lw=1)
    ax.text(0.505, len(r) - 0.55, "no information", color=INK2, fontsize=8.5)
    ax.set_xlim(0.45, 1.0)
    ax.set_title("AUC of the minimum balance on tougher samples: the signal holds on finished loans and out of time")
    ax.grid(axis="y", visible=False)
    save(fig, "fig10_robustness.png")


def headline_numbers(t: dict) -> dict:
    k = t["q01_portfolio_overview"].set_index("metric")["value"]
    rule = t["q08_referral_rule"].set_index("threshold_czk")
    cut = dev_cutoff(t)
    zero = rule.loc[0]
    rank = t["q06_feature_ranking"].set_index("feature")
    rec = t["q10_balance_reconciliation"].set_index("result")
    beh = t["q04_pre_loan_behaviour"].set_index("feature")
    bins = t["q05_woe_bins"].query("feature == 'min_balance_90d'").sort_values("bin")
    rob = t["q13_robustness_out_of_time"].set_index("sample")
    full = rule.loc[cut["threshold"]]
    return {
        "clients": int(k["clients"]), "accounts": int(k["accounts"]),
        "transactions": int(k["transactions"]), "loans": int(k["loans"]),
        "default_rate_pct": float(k["default_rate_pct"]),
        "default_rate_by_volume_pct": float(k["default_rate_by_volume_pct"]),
        "loans_to_owners_under_18": int(k["loans_to_owners_under_18"]),
        "loans_branch_outside_home_district": int(k["loans_branch_outside_home_district"]),
        "min_balance_q1_default_rate_pct": float(bins.default_rate_pct.iloc[0]),
        "min_balance_q5_default_rate_pct": float(bins.default_rate_pct.iloc[-1]),
        "dev_cutoff_czk": cut["threshold"],
        "oot_pct_referred": cut["oot_referred"], "oot_pct_caught": cut["oot_caught"],
        "oot_auc_min_balance": cut["oot_auc"],
        "dev_auc_min_balance": float(rob.loc["development 1993-1996", "auc_min_balance"]),
        "finished_auc_min_balance": float(rob.loc["finished loans only (A vs B)", "auc_min_balance"]),
        "full_cutoff_pct_referred": float(full.pct_referred),
        "full_cutoff_pct_caught": float(full.pct_defaults_caught),
        "full_cutoff_auto_rate_pct": float(full.default_rate_auto_approved_pct),
        "negative_day_loans": int(zero.tp + zero.fp), "negative_day_defaults": int(zero.tp),
        "iv_min_balance": float(rank.loc["min_balance_90d", "information_value"]),
        "auc_min_balance": float(rank.loc["min_balance_90d", "auc"]),
        "iv_home_unemployment": float(rank.loc["home_unemployment_96", "information_value"]),
        "median_avg_balance_repaid": float(beh.loc["Median average balance (CZK)", "repaid_or_current"]),
        "median_avg_balance_defaulted": float(beh.loc["Median average balance (CZK)", "defaulted"]),
        "median_min_balance_repaid": float(beh.loc["Median minimum balance (CZK)", "repaid_or_current"]),
        "median_min_balance_defaulted": float(beh.loc["Median minimum balance (CZK)", "defaulted"]),
        "recon_links": int(rec.day_links.sum()),
        "recon_exact_pct": float(rec.loc["1 exact match", "pct_of_links"]),
        "recon_rounding_pct": float(rec.loc["2 rounding (<= 0.50 CZK)", "pct_of_links"]),
        "recon_material_links": int(rec.loc["3 material break", "day_links"]),
        "recon_material_accounts": int(rec.loc["3 material break", "accounts_affected"]),
    }


def main() -> None:
    FIGURES.mkdir(parents=True, exist_ok=True)
    with connect() as conn:
        t = run_queries(conn)
    for f in (fig_headline, fig_trajectory, fig_ranking, fig_vintage, fig_region,
              fig_trends, fig_segments, fig_reconciliation, fig_tradeoff, fig_robustness):
        f(t)
    res = headline_numbers(t)
    (ROOT / "reports" / "results.json").write_text(json.dumps(res, indent=2))
    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    main()
