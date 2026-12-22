"""Prepare the aggregated tables behind the Excel summary and the Tableau dashboard.

Run after scripts 02 and 03, from the project root:  python scripts/04_dashboard_data.py
Everything written to data/processed/ is aggregated: no household, basket or product rows.
"""
from importlib import import_module
from pathlib import Path
import os

import duckdb
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
PROCESSED = ROOT / "data" / "processed"
effect = import_module("02_campaign_effect")

CAMPAIGN_WEEKS = """
    SELECT m.campaign_id, m.recipient, w.week_number AS week_from_start,
           SUM(m.weight) AS households,
           SUM(m.weight * COALESCE(s.sales, 0)) AS weighted_sales
    FROM matched m
    CROSS JOIN (SELECT UNNEST(RANGE(-16, 6)) AS week_number) w
    LEFT JOIN (
        SELECT c.campaign_id, d.household_id,
               CAST(FLOOR((d.sale_date - c.start_date) / 7.0) AS INTEGER) AS week_number, SUM(d.sales)::DOUBLE AS sales
        FROM household_days d JOIN stg_campaigns c ON d.sale_date BETWEEN c.start_date - 112 AND c.end_date
        GROUP BY ALL
    ) s USING (campaign_id, household_id, week_number)
    GROUP BY ALL ORDER BY ALL
"""

PROMO_CATEGORIES = """
    SELECT n.category_name, n.aisle, p.brand, p.state,
           SUM(p.state_units) AS units, SUM(p.state_term) AS state_term, SUM(p.normal_term) AS normal_term
    FROM mart_promo_product p JOIN names n USING (category)
    GROUP BY ALL ORDER BY ALL
"""


def save(df: pd.DataFrame, name: str) -> None:
    df.to_csv(PROCESSED / f"{name}.csv", index=False, lineterminator="\n")
    print(f"export  {name}: {len(df)} rows")


def main() -> None:
    os.chdir(ROOT)
    df = effect.load()
    type_a = df[df["campaign_type"] == "Type A"]
    matched = pd.concat(effect.match(g) for _, g in type_a.groupby("campaign_id"))
    matched = matched.loc[matched["weight"] > 0, ["campaign_id", "household_id", "recipient", "weight"]]
    names = pd.read_csv("docs/category_names.csv")

    con = duckdb.connect("data/promo.duckdb", read_only=True)
    con.register("matched", matched)
    con.register("names", names)

    weeks = con.execute(CAMPAIGN_WEEKS).df()
    weeks["group"] = weeks.pop("recipient").map({1: "Recipients", 0: "Similar households"})
    # Weeks before the start are -16 to -1; the first campaign week is 1.
    weeks["week_from_start"] += (weeks["week_from_start"] >= 0).astype(int)
    save(weeks.round(4), "campaign_weeks")
    save(con.execute(PROMO_CATEGORIES).df().round(6), "promo_categories")
    con.close()


if __name__ == "__main__":
    main()
