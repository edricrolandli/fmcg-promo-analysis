# Dashboard: how it is built

[Open the dashboard](https://public.tableau.com/views/FMCGPromoAnalysis/Campaigns?:showVizHome=no) (Tableau Public). Two pages: one for the coupon campaigns, one for display and mailer promotions. Without filters, every number matches the SQL and Python results in [`reports/results/`](../reports/results).

## Data sources
| Source | File | Contents | Used on |
|---|---|---|---|
| `dashboard_campaigns` | [`dashboard_campaigns.csv`](../data/processed/dashboard_campaigns.csv) | Coupon use per campaign, and weekly sales of the matched households | page 1 |
| `dashboard_promos` | [`dashboard_promos.csv`](../data/processed/dashboard_promos.csv) | Units per category, brand type and placement, and per week around a promo | page 2 |

Both files are written by [`scripts/04_dashboard_data.py`](../scripts/04_dashboard_data.py) and hold totals only, with no household or product rows. They store the top and bottom of each ratio instead of the ratio itself, so the numbers stay correct when a filter combines several categories or campaigns.

## Metrics
| Metric | How it is calculated |
|---|---|
| Coupon use rate | Households using a coupon / recipients |
| Coupons per household | Coupons used / households using a coupon |
| Weekly sales per household | FMCG sales / households, for recipients and for similar households |
| Difference from similar households | Change in weekly sales since weeks 16 to 5 before the campaign, recipients minus similar households |
| Units vs normal weeks | Units sold / units expected in normal weeks of the same product and store; 2.0x means twice as many |
| After promo vs normal weeks | The same ratio for the first two weeks after a promo |

Full definitions: [`docs/metric_definitions.md`](../docs/metric_definitions.md).

## Pages
**1. Campaigns: "Do coupon campaigns raise spending?"**
Weekly sales of recipients and similar households, the difference between them before and during the campaign, and coupon use by campaign type and by campaign.
Check values: 19 campaigns · 5,657 recipients · coupon use 13.2% (Type A 16.6%, B 7.1%, C 7.0%) · 2.68 coupons per household · difference $2.84 in the last 4 weeks before and $3.16 during the campaign.

**2. Promotions: "What sells more on promo?"**
Units before, during and after a promo, units by placement, and the top 15 categories.
Check values: 427,544 units on promo · 2.6x on promo · 1.2x after promo · display and mailer 4.3x, display only 2.4x, mailer only 2.3x · bacon 10.4x.

## Filters
| Filter | Changes |
|---|---|
| Campaign type | Coupon use cards and charts |
| Type A campaign | Weekly sales and the difference chart, which exist only for the Type A campaigns 8, 13 and 18 |
| Aisle, Brand | Everything on page 2 |

The highest bar is always blue, so the highlight moves with the filters.

## Reading the numbers
- The difference during the campaign is **not** a proven campaign effect: most of it was already there before the first coupon was sent.
- Some bars rest on few households or units. Campaign 3 has 12 recipients, and private-label frozen dinners sold 60 units on promo.
- The cards count all FMCG categories. The category chart uses the 93 categories with enough sales to compare.
- The promo week is 2.8x in the weekly chart and 2.6x in the card because the base differs: weeks at least five weeks away from any promo, against all normal weeks.

## Visual design
Chart titles say what is shown, not what was found, so they stay correct under any filter. The findings are in the [main README](../README.md) and the [one-page summary](../reports/one_page_summary.pdf).

Each page has the same layout: the question, the page buttons and the filters on top, then the key numbers, then the charts. Every chart sits in its own white card with a thin border on a light grey background.

| Color | Meaning | Example |
|---|---|---|
| Blue | The value to look at first | Highest category, campaign recipients |
| Grey | What it is compared with | Other categories, similar households |
| Orange | A problem | The difference that existed before the campaign |
