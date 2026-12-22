"""Build the whole project from the raw Parquet files.

Run from the project root:  python scripts/run_pipeline.py

Steps
1. Run sql/01_staging.sql, 02_cleaning.sql, 03_marts.sql into data/promo.duckdb
2. Run sql/checks.sql and stop if any data test fails
3. Export the reporting marts to data/processed/
4. Run every named query in sql/04_analysis.sql and save each result to reports/results/
"""
from pathlib import Path
import os
import re
import sys

import duckdb

ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / "sql"
PROCESSED = ROOT / "data" / "processed"
RESULTS = ROOT / "reports" / "results"

BUILD_STEPS = ["01_staging.sql", "02_cleaning.sql", "03_marts.sql"]
EXPORTS = ["mart_campaigns"]


def named_queries(text: str) -> dict[str, str]:
    """Split a SQL file on '-- name: <query_name>' markers."""
    parts = re.split(r"^-- name:\s*(\w+)\s*$", text, flags=re.MULTILINE)
    return {name: body.strip().rstrip(";") for name, body in zip(parts[1::2], parts[2::2])}


def main() -> None:
    os.chdir(ROOT)  # SQL files read Parquet files with paths relative to the project root
    con = duckdb.connect("data/promo.duckdb")

    for step in BUILD_STEPS:
        con.execute((SQL / step).read_text(encoding="utf-8"))
        print(f"built   {step}")

    checks = con.execute((SQL / "checks.sql").read_text(encoding="utf-8")).fetchall()
    failed = [c for c in checks if not c[1]]
    for name, passed, detail in checks:
        print(f"{'PASS' if passed else 'FAIL'}    {name} ({detail})")
    if failed:
        sys.exit(f"{len(failed)} data test(s) failed")

    PROCESSED.mkdir(parents=True, exist_ok=True)
    for mart in EXPORTS:
        out = PROCESSED / f"{mart}.csv"
        con.execute(f"COPY (SELECT * FROM {mart} ORDER BY ALL) TO '{out.as_posix()}' (HEADER)")
        print(f"export  {out.relative_to(ROOT)}")

    analysis = SQL / "04_analysis.sql"
    if analysis.exists():
        RESULTS.mkdir(parents=True, exist_ok=True)
        for name, query in named_queries(analysis.read_text(encoding="utf-8")).items():
            df = con.execute(query).df()
            df.to_csv(RESULTS / f"{name}.csv", index=False, lineterminator="\n")
            print(f"result  {name}: {len(df)} rows")

    con.close()


if __name__ == "__main__":
    main()
