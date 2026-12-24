# FMCG Promo Analysis: Do Promotions Really Increase Sales?

Analysis of one year of FMCG purchases by **2,469 households (141,086 shopping trips, 4.18M USD)**, written as if for an FMCG trade-marketing team.

**Short answer:** products sell more units in weeks when they are on display or in the mailer, but the data does not prove that coupon campaigns made households spend more.

**Tools:** SQL (DuckDB) · Python (pandas, statsmodels, matplotlib) · Excel (PivotTable, SUMIFS, VLOOKUP, INDEX/MATCH) · Tableau Public

**Dashboard:** [FMCG Promo Analysis](https://public.tableau.com/views/FMCGPromoAnalysis/Campaigns?:showVizHome=no) (2 pages: Campaigns, Promotions; [how it is built](dashboard/README.md)) · **Excel summary:** [`campaign_summary.xlsx`](reports/campaign_summary.xlsx) (pivot table, lookups, check against SQL) · **Notebook:** [`notebooks/analysis.ipynb`](notebooks/analysis.ipynb) · **One-page summary:** [PDF](reports/one_page_summary.pdf)

---

## 1. Business problem
Promotions cost money, and shoppers who receive them are often the ones who already buy the most. The questions:

1. **Campaigns:** do households that receive a campaign spend more than similar households that do not?
2. **Campaign types:** which type (A, B or C) has the highest coupon use and the largest change in spend?
3. **Categories:** which categories sell more when products are on display or in the mailer, and do sales drop afterwards?

## 2. Data
[The Complete Journey](https://github.com/bradleyboehmke/completejourney) by 84.51°, from the `completejourney` R package (package license: CC0): 1,469,307 purchase rows in 2017, 27 campaigns, 2,102 coupon redemptions, and 20.9 million rows of weekly display and mailer records. The raw files and household-level tables are not stored in this repository.

Main data-quality issues and how they were handled ([full cleaning log](docs/cleaning_log.md)):

| Issue | Decision |
|---|---|
| Timestamps are stored in UTC, so days and weeks are shifted | Convert to US Eastern time; weeks then run Monday to Sunday |
| 9% of sales is fuel, gift cards, miscellaneous codes or coupon lines | Keep FMCG products only |
| 8 of 112 stores have weeks without promo records | Use the 104 stores with complete records for question 3 |
| Campaigns overlap: many households receive several at once | Compare only households with no other campaign in the period |

## 3. Method
```
raw files ─► sql/01_staging.sql ─► sql/02_cleaning.sql ─► sql/03_marts.sql ─► sql/checks.sql (data tests)
                                                               │
                  ┌────────────────────────────────────────────┼──────────────────────────────┐
                  ▼                                            ▼                              ▼
       sql/04_analysis.sql                     scripts/02_campaign_effect.py      scripts/03_promo_lift.py
       (simple comparisons,                    (matched comparison,               (lift by category,
        coupon use, promo weeks)                pre-check, robustness)             95% intervals)
                  └────────────────────────────────────────────┼──────────────────────────────┘
                                                               ▼
                                         reports/results/*.csv ─► notebooks/analysis.ipynb (charts)
                                         data/processed/*.csv  ─► Excel summary, Tableau dashboard
```
- Metrics were defined **before** the results were calculated: [`docs/metric_definitions.md`](docs/metric_definitions.md).
- Each campaign recipient is paired with a household that bought in a similar way before the campaign. The change in spending is then compared (difference in differences).
- A **pre-check** compares the two groups in the four weeks before the campaign, when no coupon had been sent. A gap there means the groups were already different.
- Nine data tests run on every build.

## 4. Findings

**1. The campaign effect is not proven.** Recipients of the big Type A campaigns spend about three times as much as other households, but they already did before the campaign. Compared with similar households, they spent **$3.16 more per week** (95% interval 0.27 to 6.05, p = 0.03). That looks like a success, but **$2.84 of the gap was already there before any coupon was sent**. Measured from the last four weeks before the campaign, the difference is **$0.33** (−2.83 to 3.48, p = 0.84). Other methods also give positive estimates ($0.33 to $3.16), but most are not statistically significant, and the significant ones compare groups that already differed before the campaign ([all estimates](reports/results/q1_robustness.csv)).
![Weekly sales of recipients and similar households](reports/figures/fig1_campaign_matched_sales.png)
![Estimated differences](reports/figures/fig2_campaign_effect.png)

**2. Type A has the highest coupon use: 16.6% of recipients, against 7.1% for Type B and 7.0% for Type C.** The gap remains among the 836 households that received both A and B (19.6% vs 7.1%). Type A campaigns also cover far more products and last longer than Type B, so the type alone does not explain it. Coupons are mostly used by households that already spend a lot: 28.7% in the highest-spending fifth, 5.3% in the lowest. The change in spend cannot be compared between types, because only 48 Type B recipients could be matched.
![Coupon use by campaign type](reports/figures/fig3_redemption_by_type.png)

**3. Products sell 1.5 to 2.6 times as many units in promo weeks.** The higher number compares promo weeks with normal weeks of the same product and store. The lower one compares stores with and without the promo in the same week, which removes season and chain-wide price cuts. Bacon (10.4x), breakfast sausage (4.9x), chicken (4.6x), ice cream (4.2x) and pork (3.9x) rise the most and come back close to normal. Candy and baking products also rise, but stay high after the promo, so part of that is the season.
![Lift by category](reports/figures/fig4_category_lift.png)

**4. No sign of a drop after promos.** Units stay 37% above normal in the first week after a promo and 5% above in the fourth. Sales do not fall below normal, so there is no sign that shoppers only bought ahead. Units were also **26% above normal in the week before the promo**, so something else, such as an earlier price cut or the season, may explain part of the lift.
![Units before, during and after a promo](reports/figures/fig5_weeks_around_promo.png)

## 5. Recommendation
**Hold out a random group from the next Type A campaign.** Leave some of the selected households without coupons and compare the two groups. Size matters: in a campaign as large as campaign 18 (1,133 recipients), holding out 10% would reliably detect (80% power) only a difference of about $7 per week, and even an equal split only about $4. For a difference near $3, run the holdout across several campaigns. Today the campaign goes to households that already spend more, so even a careful comparison cannot separate the campaign from the customers it was sent to.

## 6. Limitations
- Observational data: campaigns were not sent at random, so the results show differences and not proven causes.
- The matched comparison covers 742 of the 3,286 recipients of campaigns 8, 13 and 18. The others received another campaign in the same period, or had no close match. The matched households spend less than the average recipient.
- Discounts are only visible when a product was sold. 92% of units sold while a product was only in the mailer were also discounted, so the promo lift includes the price cut.
- Units come from the households in the panel, not from total store sales.
- There is no cost or margin data, so return on investment cannot be calculated.
- US data from 2017; shopping habits in Indonesia may differ.

## 7. How to run
```bash
pip install -r requirements.txt
python scripts/00_get_data.py          # downloads about 40 MB and converts it to Parquet
python scripts/01_profile_raw.py       # data-quality profile
python scripts/run_pipeline.py         # builds data/promo.duckdb, runs the tests, writes reports/results
python scripts/02_campaign_effect.py   # matched campaign comparison
python scripts/03_promo_lift.py        # promo lift by category
python scripts/04_dashboard_data.py    # aggregated tables for the Tableau dashboard
jupyter nbconvert --to notebook --execute --inplace notebooks/analysis.ipynb
```

## Repository structure
```
sql/            staging, cleaning, marts, analysis queries and data tests
scripts/        data download, profiling, pipeline runner, statistical comparisons
notebooks/      charts and explanation
dashboard/      data, metrics and filters of the dashboard
docs/           metric definitions, cleaning log, readable category names
data/processed/ aggregated tables for Excel and Tableau
reports/        one-page summary, Excel summary, figures, query results, data-quality profile
```
