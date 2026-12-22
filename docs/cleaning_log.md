# Cleaning log

Raw data profile: [`reports/data_quality_profile.txt`](../reports/data_quality_profile.txt) (from `scripts/01_profile_raw.py`).
Each decision is tagged in the SQL files.

| ID | Issue found | Decision | Rows affected | Why |
|---|---|---|---|---|
| C1 | Timestamps are stored in UTC. The last sale appears on 1 Jan 2018 and weeks start mid-day. | Convert to US Eastern time. | all | After the change every sale is in 2017 and weeks run Monday to Sunday. Coupon dates also agree better: 1,935 of 2,102 redemptions fall on a day when the household used a coupon, against 1,680 in UTC. |
| C2 | 9% of sales is not FMCG: fuel, gift cards, miscellaneous codes, coupon lines. 4,836 rows have no match in the product table. | Keep only products outside these groups. | 23,891 rows, 411,809 USD | The project is about FMCG. Fuel would also add large, unrelated swings to weekly spending. |
| C3 | 2 of the 2,469 households never bought an FMCG product. | Keep them with zero sales. | 2 households | Dropping them would make the comparison group look as if it spends more than it does. |
| C4 | 4,872 repeated rows in the coupon table. | Keep one row per campaign and product. | 4,872 rows | Repeats would count the same product more than once. |
| C5 | 12,785 product-store-weeks have two placement rows. | Merge into one row per product, store and week. | 12,785 rows | One promo week should count once. |
| C6 | Week 1 has one day only. | Leave it out of weekly promo comparisons. | week 1 | One day of sales is not comparable with a full week. |
