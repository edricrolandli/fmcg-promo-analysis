"""Promo lift by category with confidence intervals (question 3).

Run after the pipeline, from the project root:  python scripts/03_promo_lift.py
Method: docs/metric_definitions.md. Result: reports/results/q3_lift_by_category.csv
"""
from pathlib import Path
import os

import duckdb
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
MIN_PRODUCTS, MIN_UNITS, DRAWS = 20, 500, 2000


def lift(df: pd.DataFrame) -> float:
    return df["state_term"].sum() / df["normal_term"].sum()


def interval(df: pd.DataFrame, rng: np.random.Generator) -> tuple[float, float]:
    """95% interval from resampling the products of a category."""
    top, bottom = df["state_term"].to_numpy(float), df["normal_term"].to_numpy(float)
    draws = rng.integers(0, len(df), (DRAWS, len(df)))
    return tuple(np.percentile(top[draws].sum(axis=1) / bottom[draws].sum(axis=1), [2.5, 97.5]))


def main() -> None:
    os.chdir(ROOT)
    con = duckdb.connect("data/promo.duckdb", read_only=True)
    df = con.execute("""SELECT * FROM mart_promo_product
                        WHERE state IN ('any_promo', 'after_promo') ORDER BY ALL""").df()
    # Products on sale (or promoted) in at least 48 weeks: a check without seasonal items.
    all_year = con.execute("""SELECT product_id FROM (
                                  SELECT product_id, week FROM clean_transactions WHERE week > 1
                                  UNION ALL SELECT product_id, week FROM clean_promo_weeks)
                              GROUP BY product_id HAVING COUNT(DISTINCT week) >= 48""").df()["product_id"]
    con.close()

    rng = np.random.default_rng(42)
    rows = []
    for category, group in df.groupby("category"):
        promo, after = group[group["state"] == "any_promo"], group[group["state"] == "after_promo"]
        if len(promo) < MIN_PRODUCTS or min(promo["state_units"].sum(), promo["normal_units"].sum()) < MIN_UNITS:
            continue
        low, high = interval(promo, rng)
        after_low, after_high = interval(after, rng)
        rows.append({
            "category": category, "products": len(promo), "promo_units": int(promo["state_units"].sum()),
            "promo_lift": lift(promo), "ci_low": low, "ci_high": high,
            "after_promo": lift(after), "after_ci_low": after_low, "after_ci_high": after_high,
            "promo_lift_all_year_products": lift(promo[promo["product_id"].isin(all_year)]),
        })
    names = pd.read_csv("docs/category_names.csv")
    out = names.merge(pd.DataFrame(rows), on="category", how="right", validate="one_to_one")
    assert out["category_name"].notna().all(), "category without a readable name"
    out = out.sort_values("promo_lift", ascending=False).round(3)
    out.to_csv("reports/results/q3_lift_by_category.csv", index=False, lineterminator="\n")
    print(f"{len(out)} categories\n{out.head(12).to_string(index=False)}")


if __name__ == "__main__":
    main()
