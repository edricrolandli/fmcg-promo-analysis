# Metric definitions

Every number in this project is computed from these definitions. They were written before the results were calculated.

## Basics
| Metric | Definition | Source |
|---|---|---|
| **Analysis period** | 2017-01-01 to 2017-12-31, in store local time (US Eastern). | `transactions.transaction_timestamp` |
| **Week** | The dataset's own week number: Monday to Sunday, weeks 1 to 53. Week 1 has one day. | `transactions.week` |
| **FMCG sales** | Sum of `sales_value` after removing fuel, gift cards, miscellaneous codes and coupon lines (see `docs/cleaning_log.md`). This is what the retailer receives after the loyalty discount. | `transactions`, `products` |
| **Trip** | Distinct `basket_id` with at least one FMCG product. | `transactions` |
| **Units** | Sum of `quantity`. | `transactions` |

Currency is US dollars.

## Question 1: campaign effect
| Metric | Definition |
|---|---|
| **Baseline** | Weeks 16 to 5 before the campaign starts (84 days). |
| **Pre-check** | The 4 weeks before the campaign starts (28 days). Nothing has been sent yet, so the two groups should not differ. |
| **Campaign period** | Start date to end date, both included. |
| **Recipient** | Household on the campaign's mailing list, with no other campaign active from the start of the baseline to the end of the campaign. |
| **Comparison household** | Household not on the list, with the same rule: no campaign at all in that time. |
| **Matching** | Each recipient is paired with the most similar comparison household in the same campaign, using baseline sales, trips, active weeks and trend. The propensity score may differ by at most 0.2 standard deviations; recipients without such a match are left out and counted. A comparison household can be used more than once. |
| **Campaign effect** | (Recipient campaign period − recipient baseline) − (matched household campaign period − matched household baseline), in FMCG sales per household per week. |

Main result: the Type A campaigns 8, 13 and 18 together. Campaign 27 is left out because it starts less than 16 weeks after the data begins.

## Question 2: campaign types
| Metric | Definition |
|---|---|
| **Redemption rate** | Recipients who used at least one coupon of the campaign / all recipients. |
| **Complete campaign** | Campaign that starts and ends in 2017. Only these are compared. |
| **Effect by type** | Same method as question 1. Type C is not estimated: almost all of its recipients also received other campaigns at the same time. |

## Question 3: display and mailer
| Metric | Definition |
|---|---|
| **Promo week** | Week in which a product is on display or in the mailer in a store. Every row in the promotions table is one of these. |
| **After-promo week** | The first or second week after a promo ends, without a new promo. |
| **Normal week** | Any other week in which the product is on sale. |
| **Stores** | The 104 stores with promo records in every week. |
| **Promo lift** | Units per store-week in promo weeks / units per store-week in normal weeks, compared within the same product and store. 1.50 means 50% more. |
| **Categories shown** | At least 20 products, 500 units in promo weeks and 500 units in normal weeks. |
| **After-promo change** | The same ratio for after-promo weeks. Below 1.00 means shoppers bought ahead during the promo. |

Price discounts are reported separately. The data only shows a discount when the product was sold, so weeks with a discount and no sales are invisible. Products on display or in the mailer are often discounted too, so the lift includes the price cut.
