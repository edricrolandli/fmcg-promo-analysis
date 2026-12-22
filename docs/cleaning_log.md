# Cleaning log

Raw data profile: [`reports/data_quality_profile.txt`](../reports/data_quality_profile.txt) (from `scripts/01_profile_raw.py`).
Each decision is tagged in the SQL files.

| ID | Issue found | Decision | Rows affected | Why |
|---|---|---|---|---|
| C1 | Timestamps are stored in UTC. The last sale appears on 1 Jan 2018 and weeks start mid-day. | Convert to US Eastern time. | all | After the change every sale is in 2017 and weeks run Monday to Sunday. Coupon dates also agree better: 1,935 of 2,102 redemptions fall on a day when the household used a coupon, against 1,680 in UTC. |
| C2 | 9% of sales is not FMCG: fuel, gift cards, miscellaneous codes, coupon lines. 4,836 rows have no match in the product table. | Keep only products outside these groups. | 23,891 rows, 411,809 USD | The project is about FMCG. Fuel would also add large, unrelated swings to weekly spending. |
| C3 | 2 of the 2,469 households never bought an FMCG product. | Keep them with zero sales. | 2 households | Dropping them would make the comparison group look as if it spends more than it does. |
| C4 | The coupon table has 4,872 repeated rows, and several coupons can cover the same product. | Keep one row per campaign and product. | 116,204 rows become 104,011 | Repeats would count the same product more than once. |
| C5 | 12,785 product-store-weeks have two placement rows. | Merge into one row per product, store and week. | 12,785 rows | One promo week should count once. |
| C6 | Week 1 has one day only. | Leave it out of weekly promo comparisons. | week 1 | One day of sales is not comparable with a full week. |
| C7 | 8 of the 112 stores in the promotions table have weeks without any promo record. | Use the 104 stores with records in every week (2 to 53) for question 3. | 8 stores | A gap in the records would look like a week without promos. |

## Data tests (`sql/checks.sql`, run on every build)
- no purchase rows are lost or duplicated by cleaning
- FMCG sales reconcile between the cleaned rows and the household table
- all sales fall in 2017 and every full week has 7 days
- campaign table has one row per campaign and household
- comparison households have no campaign in the comparison period
- campaign period sales reconcile with the purchase rows
- every coupon was used by a recipient inside the campaign dates
- promo units reconcile with the purchase rows
- no product and store has a negative number of normal weeks
