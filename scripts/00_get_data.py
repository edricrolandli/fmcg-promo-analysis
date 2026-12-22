"""Download The Complete Journey and convert it to Parquet for DuckDB.

Run from the project root:  python scripts/00_get_data.py

Source: the completejourney R package (https://github.com/bradleyboehmke/completejourney).
Files that already exist in data/raw/ are not downloaded again.
"""
from pathlib import Path
from urllib.request import urlretrieve

import pyreadr

BASE_URL = "https://raw.githubusercontent.com/bradleyboehmke/completejourney/master/data"
RAW = Path(__file__).resolve().parent.parent / "data" / "raw"
FILES = [
    "transactions.rds",
    "promotions.rds",
    "products.rda",
    "campaigns.rda",
    "campaign_descriptions.rda",
    "coupons.rda",
    "coupon_redemptions.rda",
    "demographics.rda",
]


def main() -> None:
    RAW.mkdir(parents=True, exist_ok=True)
    for name in FILES:
        source = RAW / name
        if not source.exists():
            urlretrieve(f"{BASE_URL}/{name}", source)
        table = next(iter(pyreadr.read_r(source).values()))
        target = source.with_suffix(".parquet")
        table.to_parquet(target, index=False)
        print(f"{target.name}: {len(table):,} rows, columns: {', '.join(table.columns)}")


if __name__ == "__main__":
    main()
