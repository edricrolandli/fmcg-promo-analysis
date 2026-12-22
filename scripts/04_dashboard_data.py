"""Prepare the two tables behind the Tableau dashboard, one per page.

Run after scripts 02 and 03, from the project root:  python scripts/04_dashboard_data.py
Everything written to data/processed/ is aggregated: no household, basket or product rows.
"""
from importlib import import_module
from pathlib import Path
import os
import re

import duckdb
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
PROCESSED = ROOT / "data" / "processed"
effect = import_module("02_campaign_effect")

# Weekly sales of matched households, week -16 to week 6 (every campaign lasts at least 6 full weeks).
CAMPAIGN_WEEKS = """
    SELECT m.campaign_id, m.recipient, w.week_number,
           SUM(m.weight) AS households, SUM(m.weight * COALESCE(s.sales, 0)) AS weekly_sales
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

COUPON_USE = """
    SELECT 'Coupon use' AS "View", campaign_id AS "Campaign", campaign_type AS "Campaign type",
           recipients AS "Recipients", redeemers AS "Households using a coupon", coupons_used AS "Coupons used"
    FROM mart_campaigns WHERE is_complete ORDER BY CAST(campaign_id AS INTEGER)
"""

SPENDING_GROUPS = {1: "Lowest fifth", 2: "Second", 3: "Middle", 4: "Fourth", 5: "Highest fifth"}

PLACEMENTS = {"display_only": "Display only", "mailer_only": "Mailer only", "display_and_mailer": "Display and mailer",
              "any_promo": "Any promo", "after_promo": "After the promo"}


def save(df: pd.DataFrame, name: str) -> None:
    df.to_csv(PROCESSED / f"{name}.csv", index=False, lineterminator="\n")
    print(f"export  {name}: {len(df)} rows")


def named_query(name: str) -> str:
    """Return one query of sql/04_analysis.sql, so the dashboard uses the same logic as the report."""
    sql = (ROOT / "sql" / "04_analysis.sql").read_text(encoding="utf-8")
    return re.search(rf"-- name: {name}\n(.*?);", sql, re.S).group(1)


def spending_groups(con: duckdb.DuckDBPyConnection) -> pd.DataFrame:
    """Coupon use by spending before the campaign: q2_redemption_by_baseline, kept by campaign."""
    query = named_query("q2_redemption_by_baseline")
    ranked = query[: query.index("SELECT spend_group,")]
    groups = con.execute(f"""{ranked}
        SELECT 'Spending group' AS "View", campaign_id AS "Campaign", 'Type A' AS "Campaign type",
               spend_group, COUNT(*) AS "Recipients", COUNT(d.household_id) AS "Households using a coupon"
        FROM ranked r
        LEFT JOIN (SELECT DISTINCT campaign_id, household_id FROM stg_redemptions) d USING (campaign_id, household_id)
        GROUP BY ALL ORDER BY ALL""").df()
    groups["Spending group"] = groups.pop("spend_group").map(SPENDING_GROUPS)
    return groups


def campaign_page(con: duckdb.DuckDBPyConnection, matched: pd.DataFrame) -> pd.DataFrame:
    weeks = con.execute(CAMPAIGN_WEEKS).df()
    weeks = pd.DataFrame({
        "View": "Weekly sales", "Campaign": weeks["campaign_id"], "Campaign type": "Type A",
        "Group": weeks["recipient"].map({1: "Recipients", 0: "Similar households"}),
        # Weeks before the start are -16 to -1; the first campaign week is 1.
        "Week from start": weeks["week_number"] + (weeks["week_number"] >= 0),
        "Households": weeks["households"], "Total": weeks["weekly_sales"],
    })
    sign = matched["recipient"].map({1: 1, 0: -1}) * matched["weight"]
    gaps = []
    for label, column in (("Last 4 weeks before", "precheck"), ("During the campaign", "effect")):
        total = (sign * matched[column]).groupby(matched["campaign_id"]).sum()
        count = matched[matched["recipient"] == 1].groupby("campaign_id").size()
        gaps.append(pd.DataFrame({"View": "Difference", "Campaign": total.index, "Campaign type": "Type A",
                                  "Period": label, "Households": count.to_numpy(), "Total": total.to_numpy()}))
    out = pd.concat([con.execute(COUPON_USE).df(), weeks, *gaps, spending_groups(con)], ignore_index=True)
    out["Campaign"] = "Campaign " + out["Campaign"].astype(str)
    integers = ["Recipients", "Households using a coupon", "Coupons used", "Week from start", "Households"]
    return out.round(4).astype({c: "Int64" for c in integers})


def promo_page(con: duckdb.DuckDBPyConnection) -> pd.DataFrame:
    """Lift = SUM(Actual units) / SUM(Expected units), both weighted as in sql/03_marts.sql."""
    names = """COALESCE(n.category_name, 'Other categories') AS "Category", COALESCE(n.aisle, 'Other') AS "Aisle", c.brand AS "Brand" """
    states = con.execute(f"""
        SELECT 'Placement' AS "View", {names}, c.state, SUM(c.state_units) AS "Units sold",
               SUM(c.state_term) AS "Actual units", SUM(c.normal_term) AS "Expected units"
        FROM mart_promo_product c LEFT JOIN names n USING (category) GROUP BY ALL ORDER BY ALL""").df()
    states.insert(4, "Placement", states.pop("state").map(PLACEMENTS))

    # Same query as q3_weeks_around_promo, kept by category and brand instead of one total.
    query = named_query("q3_weeks_around_promo")
    query = query[: query.index("SELECT distance AS weeks_from_promo")]
    weeks = con.execute(f"""{query}
        SELECT 'Weeks around promo' AS "View", {names}, g.distance AS "Weeks from promo", SUM(g.units) AS "Units sold",
               SUM(g.units * far_weeks / (n_weeks + far_weeks)) AS "Actual units",
               SUM(far_units * n_weeks / (n_weeks + far_weeks)) AS "Expected units"
        FROM grouped g JOIN far USING (store_id, product_id) JOIN clean_products c USING (product_id)
        LEFT JOIN names n USING (category)
        WHERE far_weeks > 0 GROUP BY ALL ORDER BY ALL""").df()
    out = pd.concat([states, weeks], ignore_index=True)
    return out.round(4).astype({"Units sold": "Int64", "Weeks from promo": "Int64"})


def main() -> None:
    os.chdir(ROOT)
    df = effect.load()
    type_a = df[df["campaign_type"] == "Type A"]
    matched = pd.concat(effect.match(g) for _, g in type_a.groupby("campaign_id"))
    matched = matched[matched["weight"] > 0]

    con = duckdb.connect("data/promo.duckdb", read_only=True)
    con.register("matched", matched[["campaign_id", "household_id", "recipient", "weight"]])
    con.register("names", pd.read_csv("docs/category_names.csv"))
    save(campaign_page(con, matched), "dashboard_campaigns")
    save(promo_page(con), "dashboard_promos")
    con.close()


if __name__ == "__main__":
    main()
