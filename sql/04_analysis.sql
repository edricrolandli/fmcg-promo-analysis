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

-- Same households, two types: coupon use of households that received at least one Type A and one
-- Type B campaign, so the type difference is not only a difference between households.
-- name: q2_same_households
WITH received AS (
    SELECT ch.household_id, c.campaign_type, d.household_id IS NOT NULL AS redeemed
    FROM stg_campaign_households ch
    JOIN mart_campaigns c USING (campaign_id)
    LEFT JOIN (SELECT DISTINCT campaign_id, household_id FROM stg_redemptions) d USING (campaign_id, household_id)
    WHERE c.is_complete AND c.campaign_type IN ('Type A', 'Type B')
),
both_types AS (
    SELECT household_id FROM received GROUP BY household_id HAVING COUNT(DISTINCT campaign_type) = 2
)
SELECT campaign_type,
       COUNT(DISTINCT household_id)          AS households,
       COUNT(*)                              AS campaigns_received,
       ROUND(AVG(redeemed::INT), 4)          AS redemption_rate
FROM received SEMI JOIN both_types USING (household_id)
GROUP BY campaign_type
ORDER BY campaign_type;

-- Units by distance to the nearest promo week, against weeks at least 5 weeks away from any promo.
-- Weeks with a promo on both sides are left out.
-- name: q3_weeks_around_promo
WITH product_weeks AS (
    SELECT product_id, MIN(week) AS first_week, MAX(week) AS last_week
    FROM (SELECT product_id, week FROM clean_transactions WHERE week > 1
          UNION ALL SELECT product_id, week FROM clean_promo_weeks)
    GROUP BY product_id
),
sales AS (
    SELECT store_id, product_id, week, SUM(quantity) AS units
    FROM clean_transactions JOIN clean_promo_stores USING (store_id)
    WHERE week > 1 GROUP BY ALL
),
promo AS (
    SELECT store_id, product_id, week FROM clean_promo_weeks
    SEMI JOIN (SELECT DISTINCT store_id, product_id FROM sales) USING (store_id, product_id)
),
near AS (
    SELECT p.store_id, p.product_id, p.week + n.i AS week,
           ARG_MIN(n.i, ABS(n.i)) AS distance,
           BOOL_OR(n.i < 0) AND BOOL_OR(n.i > 0) AND NOT BOOL_OR(n.i = 0) AS both_sides
    FROM promo p
    CROSS JOIN (SELECT UNNEST(RANGE(-4, 5)) AS i) n
    JOIN product_weeks pw USING (product_id)
    WHERE p.week + n.i BETWEEN pw.first_week AND pw.last_week
    GROUP BY ALL
),
near_units AS (
    SELECT n.*, COALESCE(s.units, 0) AS units
    FROM near n LEFT JOIN sales s USING (store_id, product_id, week)
),
far AS (
    SELECT n.store_id, n.product_id,
           ANY_VALUE(pw.last_week - pw.first_week + 1) - n.near_weeks AS far_weeks,
           SUM(s.units) - n.near_total                                AS far_units
    FROM (SELECT store_id, product_id, COUNT(*) AS near_weeks, SUM(units) AS near_total
          FROM near_units GROUP BY ALL) n
    JOIN sales s USING (store_id, product_id)
    JOIN product_weeks pw USING (product_id)
    GROUP BY n.store_id, n.product_id, n.near_weeks, n.near_total
),
grouped AS (
    SELECT store_id, product_id, distance, COUNT(*) AS n_weeks, SUM(units) AS units
    FROM near_units WHERE NOT both_sides GROUP BY ALL
)
SELECT distance AS weeks_from_promo,
       SUM(n_weeks) AS product_store_weeks,
       ROUND(SUM(units * far_weeks / (n_weeks + far_weeks)) / SUM(far_units * n_weeks / (n_weeks + far_weeks)), 3) AS lift
FROM grouped JOIN far USING (store_id, product_id)
WHERE far_weeks > 0
GROUP BY distance
ORDER BY distance;

-- Second method: the same product in the same week, stores with the promo against stores without it.
-- Season and chain-wide price cuts are the same on both sides. Stores are weighted by their usual units.
-- name: q3_same_week_check
WITH sales AS (
    SELECT store_id, product_id, week, SUM(quantity) AS units
    FROM clean_transactions JOIN clean_promo_stores USING (store_id)
    WHERE week > 1 GROUP BY ALL
),
store_size AS (SELECT store_id, SUM(units) / 52 AS size FROM sales GROUP BY store_id),
pairs AS (SELECT DISTINCT store_id, product_id FROM sales),
product_size AS (SELECT product_id, SUM(size) AS size FROM pairs JOIN store_size USING (store_id) GROUP BY product_id),
promoted AS (
    SELECT w.product_id, w.week, SUM(z.size) AS size, SUM(COALESCE(s.units, 0)) AS units
    FROM clean_promo_weeks w
    JOIN pairs USING (store_id, product_id)
    JOIN store_size z USING (store_id)
    LEFT JOIN sales s USING (store_id, product_id, week)
    GROUP BY ALL
),
compared AS (
    SELECT p.product_id, p.week, p.size, p.units,
           ps.size - p.size                 AS other_size,
           COALESCE(t.units, 0) - p.units   AS other_units
    FROM promoted p
    JOIN product_size ps USING (product_id)
    LEFT JOIN (SELECT product_id, week, SUM(units) AS units FROM sales GROUP BY ALL) t USING (product_id, week)
)
SELECT COUNT(DISTINCT product_id) AS products, SUM(units) AS promo_units,
       ROUND(SUM(units * other_size / (size + other_size)) / SUM(other_units * size / (size + other_size)), 3) AS lift
FROM compared
WHERE other_size > 0.01;
