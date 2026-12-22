"""Profile the raw tables before any cleaning decision.

Run from the project root:  python scripts/01_profile_raw.py
Writes reports/data_quality_profile.txt
"""
from pathlib import Path
import os

import duckdb

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "reports" / "data_quality_profile.txt"

SECTIONS = {
    "Transactions: size and period": """
        SELECT COUNT(*) AS rows, COUNT(DISTINCT household_id) AS households,
               COUNT(DISTINCT basket_id) AS baskets, COUNT(DISTINCT store_id) AS stores,
               COUNT(DISTINCT product_id) AS products,
               MIN(transaction_timestamp) AS first_sale, MAX(transaction_timestamp) AS last_sale,
               ROUND(SUM(sales_value), 2) AS sales_value
        FROM 'data/raw/transactions.parquet'""",
    "Transactions: suspicious values": """
        SELECT COUNT(*) FILTER (sales_value < 0) AS negative_sales,
               COUNT(*) FILTER (sales_value = 0) AS zero_sales,
               COUNT(*) FILTER (quantity <= 0) AS zero_quantity,
               COUNT(*) FILTER (quantity > 100) AS quantity_over_100,
               COUNT(*) FILTER (retail_disc < 0 OR coupon_disc < 0 OR coupon_match_disc < 0) AS negative_discounts,
               COUNT(*) FILTER (retail_disc > 0) AS with_retail_disc,
               COUNT(*) FILTER (coupon_disc > 0) AS with_coupon_disc,
               COUNT(*) FILTER (household_id IS NULL OR product_id IS NULL OR transaction_timestamp IS NULL) AS missing_keys
        FROM 'data/raw/transactions.parquet'""",
    "Transactions: exact duplicate rows": """
        SELECT COUNT(*) - (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM 'data/raw/transactions.parquet')) AS duplicate_rows
        FROM 'data/raw/transactions.parquet'""",
    "Transactions: products missing from the product table": """
        SELECT COUNT(*) AS rows, ROUND(SUM(sales_value), 2) AS sales_value
        FROM 'data/raw/transactions.parquet'
        WHERE product_id NOT IN (SELECT product_id FROM 'data/raw/products.parquet')""",
    "Transactions by month": """
        SELECT strftime(transaction_timestamp, '%Y-%m') AS month, COUNT(DISTINCT household_id) AS households,
               COUNT(DISTINCT basket_id) AS baskets, ROUND(SUM(sales_value)) AS sales_value
        FROM 'data/raw/transactions.parquet' GROUP BY 1 ORDER BY 1""",
    "Transactions: first and last weeks": """
        SELECT week, MIN(transaction_timestamp)::DATE AS first_day, MAX(transaction_timestamp)::DATE AS last_day,
               COUNT(DISTINCT transaction_timestamp::DATE) AS days, ROUND(SUM(sales_value)) AS sales_value
        FROM 'data/raw/transactions.parquet' GROUP BY 1 HAVING week <= 2 OR week >= 52 ORDER BY 1""",
    "Departments by sales": """
        SELECT p.department, COUNT(*) AS rows, ROUND(SUM(t.sales_value)) AS sales_value,
               ROUND(SUM(t.sales_value) / SUM(SUM(t.sales_value)) OVER (), 4) AS share, MAX(t.quantity) AS max_quantity
        FROM 'data/raw/transactions.parquet' t LEFT JOIN 'data/raw/products.parquet' p USING (product_id)
        GROUP BY 1 ORDER BY 3 DESC""",
    "Products: duplicates and missing fields": """
        SELECT COUNT(*) AS rows, COUNT(DISTINCT product_id) AS products,
               COUNT(*) FILTER (department IS NULL) AS no_department,
               COUNT(*) FILTER (product_category IS NULL) AS no_category,
               COUNT(*) FILTER (brand IS NULL) AS no_brand
        FROM 'data/raw/products.parquet'""",
    "Campaigns: type, dates, reach and redemption": """
        SELECT d.campaign_id, d.campaign_type, d.start_date, d.end_date,
               date_diff('day', d.start_date, d.end_date) + 1 AS days,
               (SELECT COUNT(DISTINCT household_id) FROM 'data/raw/campaigns.parquet' c WHERE c.campaign_id = d.campaign_id) AS households,
               (SELECT COUNT(DISTINCT household_id) FROM 'data/raw/coupon_redemptions.parquet' r WHERE r.campaign_id = d.campaign_id) AS redeemers,
               (SELECT COUNT(*) FROM 'data/raw/coupon_redemptions.parquet' r WHERE r.campaign_id = d.campaign_id) AS redemptions
        FROM 'data/raw/campaign_descriptions.parquet' d ORDER BY d.start_date""",
    "Households by number of campaigns received": """
        WITH h AS (SELECT DISTINCT household_id FROM 'data/raw/transactions.parquet'),
             c AS (SELECT household_id, COUNT(DISTINCT campaign_id) AS n FROM 'data/raw/campaigns.parquet' GROUP BY 1),
             s AS (SELECT household_id, SUM(sales_value) AS sales FROM 'data/raw/transactions.parquet' GROUP BY 1)
        SELECT CASE WHEN n IS NULL THEN '0' WHEN n <= 2 THEN '1-2' WHEN n <= 5 THEN '3-5' ELSE '6+' END AS campaigns,
               COUNT(*) AS households, ROUND(AVG(sales), 2) AS avg_yearly_sales, ROUND(MEDIAN(sales), 2) AS median_yearly_sales
        FROM h LEFT JOIN c USING (household_id) JOIN s USING (household_id) GROUP BY 1 ORDER BY 1""",
    "Campaign households without transactions": """
        SELECT COUNT(DISTINCT household_id) AS households FROM 'data/raw/campaigns.parquet'
        WHERE household_id NOT IN (SELECT household_id FROM 'data/raw/transactions.parquet')""",
    "Promotions: codes": """
        SELECT display_location, mailer_location, COUNT(*) AS rows
        FROM 'data/raw/promotions.parquet' GROUP BY 1, 2 ORDER BY 3 DESC LIMIT 25""",
    "Promotions: key, coverage and overlap with sales": """
        SELECT COUNT(*) AS rows, COUNT(DISTINCT (product_id, store_id, week)) AS keys,
               COUNT(DISTINCT store_id) AS stores, COUNT(DISTINCT product_id) AS products,
               MIN(week) AS first_week, MAX(week) AS last_week
        FROM 'data/raw/promotions.parquet'""",
}


def main() -> None:
    os.chdir(ROOT)
    con = duckdb.connect()
    parts = []
    for title, query in SECTIONS.items():
        table = con.execute(query).df().to_string(index=False)
        parts.append(f"## {title}\n{table}\n")
    OUT.write_text("\n".join(parts), encoding="utf-8", newline="\n")
    print(OUT.read_text(encoding="utf-8"))


if __name__ == "__main__":
    main()
