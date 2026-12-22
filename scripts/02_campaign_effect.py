"""Matched comparison of campaign recipients and similar households (question 1, and effect by type).

Run after the pipeline, from the project root:  python scripts/02_campaign_effect.py
Method: docs/metric_definitions.md. Results are written to reports/results/.
"""
from pathlib import Path
import os

import duckdb
import numpy as np
import pandas as pd
import statsmodels.api as sm

ROOT = Path(__file__).resolve().parent.parent
RESULTS = ROOT / "reports" / "results"

FEATURES = ["log_baseline", "baseline_trend", "baseline_weekly_trips", "active_weeks"]
BALANCE = ["baseline_weekly_sales", "baseline_trend", "baseline_weekly_trips", "active_weeks"]
CALIPER_SD = 0.2


def load() -> pd.DataFrame:
    """Households with no other campaign from the start of the baseline to the end of the campaign."""
    con = duckdb.connect("data/promo.duckdb", read_only=True)
    df = con.execute("SELECT * FROM mart_campaign_households WHERE NOT has_other_campaign ORDER BY campaign_id, household_id").df()
    con.close()
    df["log_baseline"] = np.log1p(df["baseline_weekly_sales"])
    df["recipient"] = df["is_recipient"].astype(int)
    df["effect"] = df["campaign_weekly_sales"] - df["baseline_weekly_sales"]
    df["precheck"] = df["precheck_weekly_sales"] - df["baseline_weekly_sales"]
    df["trips_change"] = df["campaign_weekly_trips"] - df["baseline_weekly_trips"]
    return df


def match(group: pd.DataFrame, neighbours: int = 1, features: list[str] = FEATURES) -> pd.DataFrame:
    """Pair each recipient with the closest comparison households, with replacement."""
    x = group[features]
    z = (x - x.mean()) / x.std()
    score = sm.Logit(group["recipient"], sm.add_constant(z)).fit(disp=0).fittedvalues
    limit = CALIPER_SD * score.std()

    treated = group.index[group["recipient"] == 1]
    control = group.index[group["recipient"] == 0]
    distance = ((z.loc[treated].to_numpy()[:, None, :] - z.loc[control].to_numpy()[None, :, :]) ** 2).sum(axis=2)
    gap = np.abs(score.loc[treated].to_numpy()[:, None] - score.loc[control].to_numpy()[None, :])
    distance[gap > limit] = np.inf

    weights = pd.Series(0.0, index=group.index)
    for row, household in zip(distance, treated):
        order = np.argsort(row, kind="stable")[:neighbours]
        order = order[np.isfinite(row[order])]
        if len(order):
            weights[household] = 1.0
            weights[control[order]] += 1.0 / len(order)
    return group.assign(weight=weights)


def difference(df: pd.DataFrame, column: str) -> dict:
    """Weighted recipient minus comparison difference; standard errors clustered by household."""
    d = df[df["weight"] > 0]
    x = pd.get_dummies(d["campaign_id"], dtype=float)
    x.insert(0, "recipient", d["recipient"].astype(float))
    fit = sm.WLS(d[column], x, weights=d["weight"]).fit(
        cov_type="cluster", cov_kwds={"groups": pd.factorize(d["household_id"])[0]})
    low, high = fit.conf_int().loc["recipient"]
    return {"estimate": fit.params["recipient"], "ci_low": low, "ci_high": high, "p_value": fit.pvalues["recipient"]}


def weighted_mean(df: pd.DataFrame, column: str, recipient: int) -> float:
    d = df[df["recipient"] == recipient]
    return float(np.average(d[column], weights=d["weight"]))


def summarise(name: str, eligible: pd.DataFrame, matched: pd.DataFrame) -> dict:
    treated = matched[(matched["recipient"] == 1) & (matched["weight"] > 0)]
    row = {
        "group": name,
        "recipients": int((eligible["recipient"] == 1).sum()),
        "matched_recipients": len(treated),
        "comparison_households": int(((matched["recipient"] == 0) & (matched["weight"] > 0)).sum()),
    }
    for label, r in (("recipient", 1), ("comparison", 0)):
        for period in ("baseline", "precheck", "campaign"):
            row[f"{label}_{period}"] = weighted_mean(matched, f"{period}_weekly_sales", r)
    for prefix, column in (("precheck", "precheck"), ("effect", "effect"), ("trips", "trips_change")):
        row |= {f"{prefix}_{k}": v for k, v in difference(matched, column).items()}
    return row


def balance(matched: pd.DataFrame) -> pd.DataFrame:
    """Standardised differences before and after matching (below 0.1 counts as balanced)."""
    rows = []
    for column in BALANCE:
        sd = matched.loc[matched["recipient"] == 1, column].std()
        t, c = (matched.loc[matched["recipient"] == r, column] for r in (1, 0))
        kept = matched[matched["weight"] > 0]
        rows.append({
            "feature": column,
            "recipients_before": t.mean(), "comparison_before": c.mean(), "difference_before": (t.mean() - c.mean()) / sd,
            "recipients_after": weighted_mean(kept, column, 1), "comparison_after": weighted_mean(kept, column, 0),
            "difference_after": (weighted_mean(kept, column, 1) - weighted_mean(kept, column, 0)) / sd,
        })
    return pd.DataFrame(rows)


def regression(df: pd.DataFrame, outcome: str, controls: list[str]) -> dict:
    """All households, no matching: recipient difference after adjusting for earlier purchases."""
    x = pd.get_dummies(df["campaign_id"], dtype=float)
    x.insert(0, "recipient", df["recipient"].astype(float))
    for column in controls:
        x[column] = df[column]
        x[f"{column}_squared"] = df[column] ** 2
    fit = sm.OLS(df[outcome], x).fit(cov_type="cluster", cov_kwds={"groups": pd.factorize(df["household_id"])[0]})
    low, high = fit.conf_int().loc["recipient"]
    return {"estimate": fit.params["recipient"], "ci_low": low, "ci_high": high, "p_value": fit.pvalues["recipient"]}


def robustness(df: pd.DataFrame) -> pd.DataFrame:
    """Other ways to compute the Type A effect. Added after the pre-check showed an earlier gap."""
    df = df.copy()
    df["since_precheck"] = df["campaign_weekly_sales"] - df["precheck_weekly_sales"]
    df["log_precheck"] = np.log1p(df["precheck_weekly_sales"])
    df["since_16_weeks"] = df["campaign_weekly_sales"] - (df["baseline_weekly_sales"] * 12 + df["precheck_weekly_sales"] * 4) / 16

    def matched(neighbours: int, features: list[str]) -> pd.DataFrame:
        return pd.concat(match(g, neighbours, features) for _, g in df.groupby("campaign_id"))

    rows = []
    for k in (1, 3, 5):
        pairs = matched(k, FEATURES)
        label = f"{k} closest household{'s' if k > 1 else ''}"
        rows.append({"method": label, "comparison": "gap before the campaign"} | difference(pairs, "precheck"))
        rows.append({"method": label, "comparison": "campaign vs baseline"} | difference(pairs, "effect"))
        rows.append({"method": label, "comparison": "campaign vs last 4 weeks"} | difference(pairs, "since_precheck"))
    for k in (1, 3, 5):
        pairs = matched(k, FEATURES + ["log_precheck"])
        rows.append({"method": f"{k} closest, matched on all 16 weeks", "comparison": "campaign vs 16 weeks"}
                    | difference(pairs, "since_16_weeks"))
    rows.append({"method": "regression, all households", "comparison": "gap before the campaign"}
                | regression(df, "precheck_weekly_sales", BALANCE))
    rows.append({"method": "regression, all households", "comparison": "campaign, adjusted for 16 weeks"}
                | regression(df, "campaign_weekly_sales", BALANCE + ["precheck_weekly_sales"]))
    return pd.DataFrame(rows)


def save(df: pd.DataFrame, name: str) -> None:
    df.round(4).to_csv(RESULTS / f"{name}.csv", index=False, lineterminator="\n")
    print(f"\n{name}\n{df.round(3).to_string(index=False)}")


def main() -> None:
    os.chdir(ROOT)
    df = load()
    type_a = df[df["campaign_type"] == "Type A"]
    matched_a = pd.concat(match(g) for _, g in type_a.groupby("campaign_id"))

    rows = [summarise("Type A", type_a, matched_a)]
    rows += [summarise(f"Campaign {c}", type_a[type_a["campaign_id"] == c], matched_a[matched_a["campaign_id"] == c])
             for c in ("8", "13", "18")]
    save(pd.DataFrame(rows), "q1_campaign_effect")
    save(balance(matched_a), "q1_balance")
    save(robustness(type_a), "q1_robustness")

    # Type B: only campaigns with at least 10 usable recipients can be matched.
    type_b = df[df["campaign_type"] == "Type B"]
    usable = type_b.groupby("campaign_id")["recipient"].transform("sum") >= 10
    matched_b = pd.concat(match(g) for _, g in type_b[usable].groupby("campaign_id"))
    save(pd.DataFrame([rows[0], summarise("Type B", type_b, matched_b)]), "q2_effect_by_type")


if __name__ == "__main__":
    main()
