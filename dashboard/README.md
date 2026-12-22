# Dashboard: how it is built

[Open the dashboard](https://public.tableau.com/views/FMCGPromoAnalysis/Campaigns?:showVizHome=no) (Tableau Public). Two pages: one for the coupon campaigns, one for display and mailer promotions. Without filters, every number matches the SQL and Python results in [`reports/results/`](../reports/results).

## Data sources
| Source | File | Contents | Used on |
|---|---|---|---|
| `dashboard_campaigns` | [`dashboard_campaigns.csv`](../data/processed/dashboard_campaigns.csv) | Coupon use per campaign and per household spending group, and weekly sales of the matched households | page 1 |
| `dashboard_promos` | [`dashboard_promos.csv`](../data/processed/dashboard_promos.csv) | Units per category, brand type and placement, and per week around a promo | page 2 |

Both files are written by [`scripts/04_dashboard_data.py`](../scripts/04_dashboard_data.py) and hold totals only, with no household or product rows. They store the top and bottom of each ratio instead of the ratio itself, so the numbers stay correct when a filter combines several categories or campaigns.

## Metrics
| Metric | How it is calculated |
|---|---|
| Coupon use rate | Households using a coupon / recipients |
| Household spending | Recipients of each campaign split into five equal groups by their weekly spend before the campaign |
| Weekly sales per household | FMCG sales / households, for recipients and for similar households |
| Extra weekly spend | Change in weekly sales since weeks 16 to 5 before the campaign, recipients minus similar households. "Before" is the last 4 weeks before the start, "during" is the campaign itself |
| Change in extra spend | Extra weekly spend during the campaign minus before it |
| Units vs normal weeks | Units sold / units expected in normal weeks of the same product and store; 2.0x means twice as many |
| After promo vs normal weeks | The same ratio for the first two weeks after a promo |

Full definitions: [`docs/metric_definitions.md`](../docs/metric_definitions.md).

## Pages
**1. Campaigns: "Do coupon campaigns raise spending?"**
Extra weekly spend before and during the campaign, weekly sales of recipients and similar households, and coupon use by household spending and by campaign type.
Check values: extra weekly spend $2.84 before and $3.16 during, change $0.33 · coupon use Type A 16.6%, B 7.1%, C 7.0% · highest to lowest spending fifth 28.7%, 23.0%, 17.8%, 11.7%, 5.3%.

**2. Promotions: "What sells more on promo?"**
The top 15 categories, units before, during and after a promo, and units by placement.
Check values: 427,544 units on promo · 2.6x on promo · 1.2x after promo · display and mailer 4.3x, display only 2.4x, mailer only 2.3x · bacon 10.4x.

## Filters
| Filter | Changes |
|---|---|
| Type A campaign (8, 13 or 18) | The cards, the weekly sales and coupon use by household spending. Coupon use by campaign type always shows all campaigns |
| Aisle, Brand | Everything on page 2 |

The highest bar is always blue, so the highlight moves with the filters.

## Reading the numbers
- The extra spend during the campaign is **not** a proven campaign effect: most of it was already there before the first coupon was sent.
- The Type A coupon use rate of 16.6% covers all four Type A campaigns. The other Type A numbers cover campaigns 8, 13 and 18, because campaign 27 starts too early in the data for a full comparison period.
- The dollar axis of the weekly sales chart does not start at zero, so week-to-week changes look larger than they are.
- Some bars rest on few units. Private-label frozen dinners sold 60 units on promo.
- The cards count all FMCG categories. The category chart uses the 93 categories with enough sales to compare.
- The promo week is 2.8x in the weekly chart and 2.6x in the card because the base differs: weeks at least five weeks away from any promo, against all normal weeks.

## Visual design
Chart titles say what is shown, not what was found, so they stay correct under any filter. The findings are in the [main README](../README.md) and the [one-page summary](../reports/one_page_summary.pdf).

Each page has the same layout: the navy page bar, then the question and the filters, then the key numbers, then the charts. Every chart sits in its own white card with a thin border on a light grey background.

| Color | Meaning | Example |
|---|---|---|
| Blue | The value to look at first | Highest category, campaign recipients |
| Grey | What it is compared with | Other categories, similar households |
| Orange | A problem | Extra spend that existed before the campaign |
