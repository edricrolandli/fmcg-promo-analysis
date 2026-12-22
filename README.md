# FMCG Promo Analysis: Do Promotions Really Increase Sales?

Analysis of one year of grocery purchases by **2,469 households**, written as if for an FMCG trade-marketing team.

**Status:** in progress. The raw data is downloaded and profiled; the analysis has not started, so there are no findings yet.

**Tools:** SQL (DuckDB) · Python (pandas, statsmodels) · Excel · Tableau Public

---

## 1. Business problem
Promotions cost money, and shoppers who receive them are often the ones who already buy the most. The questions:

1. **Campaigns:** do households that receive a campaign spend more than similar households that do not?
2. **Campaign types:** which type (A, B or C) has the highest coupon use and the largest change in spend?
3. **Categories:** which categories sell more when products are on display or in the mailer, and do sales drop afterwards?

## 2. Data
[The Complete Journey](https://github.com/bradleyboehmke/completejourney) by 84.51°, from the `completejourney` R package (package license: CC0): 1,469,307 purchase rows in 2017, 27 campaigns, 2,102 coupon redemptions, and 20.9 million rows of weekly display and mailer records.

The raw files and household-level tables are not stored in this repository. First look at data quality: [`reports/data_quality_profile.txt`](reports/data_quality_profile.txt).

## 3. How to run
```
pip install -r requirements.txt
python scripts/00_get_data.py      # download about 40 MB and convert to Parquet
python scripts/01_profile_raw.py   # data quality profile
```
