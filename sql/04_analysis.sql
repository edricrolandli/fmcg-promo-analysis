-- 04_analysis.sql
-- One named query per analysis. run_pipeline.py saves each result to
-- reports/results/<name>.csv, so every number in the README traces back here.
-- The matched campaign comparison is in scripts/02_campaign_effect.py.

-- name: q0_dataset_summary
SELECT
    (SELECT COUNT(*) FROM clean_households)                    AS households,
    (SELECT COUNT(DISTINCT basket_id) FROM clean_transactions) AS trips,
    (SELECT COUNT(*) FROM clean_transactions)                  AS purchase_rows,
    (SELECT SUM(sales_value) FROM clean_transactions)          AS fmcg_sales,
    (SELECT COUNT(*) FROM stg_campaigns)                       AS campaigns,
    (SELECT COUNT(DISTINCT household_id) FROM stg_campaign_households) AS households_with_campaign;

-- Q1. Simple comparison, before any matching: weekly FMCG sales per household
-- name: q1_simple_comparison
SELECT
    campaign_id,
    is_recipient,
    COUNT(*)                                 AS households,
    ROUND(AVG(baseline_weekly_sales), 2)     AS baseline,
    ROUND(AVG(precheck_weekly_sales), 2)     AS precheck,
    ROUND(AVG(campaign_weekly_sales), 2)     AS campaign_period
FROM mart_campaign_households
WHERE campaign_type = 'Type A'
GROUP BY campaign_id, is_recipient
ORDER BY CAST(campaign_id AS INTEGER), is_recipient DESC;

-- Q2. Coupon use by campaign type, campaigns that start and end in 2017
-- name: q2_redemption_by_type
SELECT
    campaign_type,
    COUNT(*)                                              AS campaigns,
    SUM(recipients)                                       AS recipients,
    SUM(redeemers)                                        AS redeemers,
    ROUND(SUM(redeemers) / SUM(recipients), 4)            AS redemption_rate,
    ROUND(MIN(redeemers / recipients), 4)                 AS lowest_campaign,
    ROUND(MAX(redeemers / recipients), 4)                 AS highest_campaign,
    ROUND(SUM(coupons_used) / SUM(redeemers), 2)          AS coupons_per_redeemer,
    CAST(MEDIAN(products) AS INTEGER)                     AS median_products,
    CAST(MEDIAN(days) AS INTEGER)                         AS median_days
FROM mart_campaigns
WHERE is_complete
GROUP BY campaign_type
ORDER BY campaign_type;

-- name: q2_campaigns
SELECT campaign_id, campaign_type, start_date, end_date, days, products, recipients, redeemers, coupons_used,
       ROUND(redeemers / recipients, 4) AS redemption_rate, is_complete
FROM mart_campaigns
ORDER BY start_date, CAST(campaign_id AS INTEGER);

-- Coupon use by how much the household already spent (Type A campaigns with a 16-week history)
-- name: q2_redemption_by_baseline
WITH ranked AS (
    SELECT m.campaign_id, m.household_id, m.baseline_weekly_sales,
           NTILE(5) OVER (PARTITION BY m.campaign_id ORDER BY m.baseline_weekly_sales, m.household_id) AS spend_group
    FROM mart_campaign_households m
    WHERE m.is_recipient AND m.campaign_type = 'Type A'
)
SELECT spend_group,
       COUNT(*)                                    AS recipients,
       ROUND(AVG(baseline_weekly_sales), 2)        AS baseline_weekly_sales,
       COUNT(d.household_id)                       AS redeemers,
       ROUND(COUNT(d.household_id) / COUNT(*), 4)  AS redemption_rate
FROM ranked r
LEFT JOIN (SELECT DISTINCT campaign_id, household_id FROM stg_redemptions) d USING (campaign_id, household_id)
GROUP BY spend_group
ORDER BY spend_group;

-- Q3. Units sold in promo weeks and after them, against normal weeks
-- name: q3_lift_by_placement
SELECT
    state,
    COUNT(*)                                        AS products,
    SUM(state_weeks)                                AS product_store_weeks,
    SUM(state_units)                                AS units,
    ROUND(SUM(state_term) / SUM(normal_term), 3)    AS lift
FROM mart_promo_product
GROUP BY state
ORDER BY lift DESC;

-- name: q3_discount_by_state
WITH states AS (
    SELECT t.is_discounted, t.quantity,
           CASE WHEN w.on_display AND w.in_mailer THEN 'display_and_mailer'
                WHEN w.on_display THEN 'display_only'
                WHEN w.in_mailer THEN 'mailer_only'
                ELSE 'not_promoted' END AS state
    FROM clean_transactions t
    JOIN clean_promo_stores USING (store_id)
    LEFT JOIN clean_promo_weeks w USING (store_id, product_id, week)
    WHERE t.week > 1
)
SELECT state, SUM(quantity) AS units,
       ROUND(SUM(quantity) FILTER (WHERE is_discounted) / SUM(quantity), 4) AS discounted_share
FROM states
GROUP BY state
ORDER BY state;
