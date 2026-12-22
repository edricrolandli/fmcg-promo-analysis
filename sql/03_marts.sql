-- 03_marts.sql
-- Tables used by the analysis. Definitions: docs/metric_definitions.md.

-- One row per household and day, FMCG sales only.
CREATE OR REPLACE TABLE household_days AS
SELECT
    household_id,
    sale_date,
    SUM(sales_value)          AS sales,
    COUNT(DISTINCT basket_id) AS trips
FROM clean_transactions
GROUP BY household_id, sale_date;

-- One row per campaign: reach, number of coupon products and coupon use.
CREATE OR REPLACE TABLE mart_campaigns AS
WITH recipients AS (
    SELECT campaign_id, COUNT(*) AS recipients FROM stg_campaign_households GROUP BY campaign_id
),
products AS (
    SELECT campaign_id, COUNT(*) AS products FROM clean_campaign_products GROUP BY campaign_id
),
redemptions AS (
    SELECT campaign_id, COUNT(DISTINCT household_id) AS redeemers, COUNT(*) AS coupons_used
    FROM stg_redemptions GROUP BY campaign_id
)
SELECT
    c.campaign_id,
    c.campaign_type,
    c.start_date,
    c.end_date,
    date_diff('day', c.start_date, c.end_date) + 1                              AS days,
    p.products,
    r.recipients,
    COALESCE(d.redeemers, 0)                                                    AS redeemers,
    COALESCE(d.coupons_used, 0)                                                 AS coupons_used,
    c.start_date >= DATE '2017-01-01' AND c.end_date <= DATE '2017-12-31'       AS is_complete,
    c.start_date - 112 >= DATE '2017-01-01' AND c.end_date <= DATE '2017-12-31' AS has_full_baseline
FROM stg_campaigns c
JOIN recipients r USING (campaign_id)
JOIN products p USING (campaign_id)
LEFT JOIN redemptions d USING (campaign_id);

-- One row per campaign and household, for campaigns with a full 16-week history.
-- Baseline: weeks 16 to 5 before the start (84 days). Pre-check: the last 28 days before the start.
CREATE OR REPLACE TABLE mart_campaign_households AS
WITH pairs AS (
    SELECT c.*, h.household_id
    FROM mart_campaigns c CROSS JOIN clean_households h
    WHERE c.has_full_baseline
),
other_campaigns AS (
    SELECT
        p.campaign_id,
        p.household_id,
        BOOL_OR(o.end_date >= p.start_date) AS during,
        TRUE                                AS any_time
    FROM pairs p
    JOIN stg_campaign_households ch ON ch.household_id = p.household_id AND ch.campaign_id <> p.campaign_id
    JOIN stg_campaigns o ON o.campaign_id = ch.campaign_id
    WHERE o.start_date <= p.end_date AND o.end_date >= p.start_date - 112
    GROUP BY p.campaign_id, p.household_id
),
spend AS (
    SELECT
        p.campaign_id,
        p.household_id,
        SUM(d.sales) FILTER (d.sale_date < p.start_date - 28)                                      AS baseline_sales,
        SUM(d.sales) FILTER (d.sale_date < p.start_date - 70)                                      AS baseline_first_half,
        SUM(d.trips) FILTER (d.sale_date < p.start_date - 28)                                      AS baseline_trips,
        COUNT(DISTINCT (d.sale_date - (p.start_date - 112)) // 7) FILTER (d.sale_date < p.start_date - 28) AS active_weeks,
        SUM(d.sales) FILTER (d.sale_date >= p.start_date - 28 AND d.sale_date < p.start_date)      AS precheck_sales,
        SUM(d.sales) FILTER (d.sale_date >= p.start_date)                                          AS campaign_sales,
        SUM(d.trips) FILTER (d.sale_date >= p.start_date)                                          AS campaign_trips
    FROM pairs p
    JOIN household_days d ON d.household_id = p.household_id
                         AND d.sale_date BETWEEN p.start_date - 112 AND p.end_date
    GROUP BY p.campaign_id, p.household_id
)
SELECT
    p.campaign_id,
    p.campaign_type,
    p.household_id,
    r.household_id IS NOT NULL                                  AS is_recipient,
    COALESCE(o.any_time, FALSE)                                 AS has_other_campaign,
    COALESCE(o.during, FALSE)                                   AS has_other_campaign_during,
    CAST(COALESCE(s.baseline_sales, 0) / 12 AS DOUBLE)          AS baseline_weekly_sales,
    CAST((COALESCE(s.baseline_sales, 0) - 2 * COALESCE(s.baseline_first_half, 0)) / 6 AS DOUBLE) AS baseline_trend,
    COALESCE(s.baseline_trips, 0) / 12                          AS baseline_weekly_trips,
    COALESCE(s.active_weeks, 0)                                 AS active_weeks,
    CAST(COALESCE(s.precheck_sales, 0) / 4 AS DOUBLE)           AS precheck_weekly_sales,
    CAST(COALESCE(s.campaign_sales, 0) AS DOUBLE) / (p.days / 7.0) AS campaign_weekly_sales,
    COALESCE(s.campaign_trips, 0) / (p.days / 7.0)              AS campaign_weekly_trips
FROM pairs p
LEFT JOIN spend s USING (campaign_id, household_id)
LEFT JOIN other_campaigns o USING (campaign_id, household_id)
LEFT JOIN stg_campaign_households r ON r.campaign_id = p.campaign_id AND r.household_id = p.household_id;

-- Promo comparison per product and state, for every product and store pair with at least one sale.
-- States: display_only, mailer_only, display_and_mailer, any_promo (the three together), after_promo.
-- Each state is compared with the normal weeks of the same product in the same store. Stores are
-- combined with Mantel-Haenszel weights:  lift = SUM(state_term) / SUM(normal_term).
-- A product counts as on sale between its first and last week anywhere in the chain.
CREATE OR REPLACE TABLE promo_pair_states AS
WITH product_weeks AS (
    SELECT product_id, MIN(week) AS first_week, MAX(week) AS last_week
    FROM (
        SELECT product_id, week FROM clean_transactions WHERE week > 1
        UNION ALL
        SELECT product_id, week FROM clean_promo_weeks
    )
    GROUP BY product_id
),
sales AS (
    SELECT store_id, product_id, week, SUM(quantity) AS units
    FROM clean_transactions JOIN clean_promo_stores USING (store_id)
    WHERE week > 1
    GROUP BY ALL
),
pairs AS (SELECT DISTINCT store_id, product_id FROM sales),
promo AS (
    SELECT w.*,
           CASE WHEN on_display AND in_mailer THEN 'display_and_mailer'
                WHEN on_display THEN 'display_only'
                ELSE 'mailer_only' END AS state
    FROM clean_promo_weeks w JOIN pairs USING (store_id, product_id)
),
state_weeks AS (
    SELECT store_id, product_id, week, state FROM promo
    UNION ALL
    SELECT DISTINCT p.store_id, p.product_id, p.week + n.i, 'after_promo'
    FROM promo p
    CROSS JOIN (VALUES (1), (2)) n(i)
    JOIN product_weeks pw ON pw.product_id = p.product_id AND p.week + n.i <= pw.last_week
    ANTI JOIN promo x ON x.store_id = p.store_id AND x.product_id = p.product_id AND x.week = p.week + n.i
),
special AS (
    SELECT w.store_id, w.product_id, w.state, COUNT(*) AS weeks, COALESCE(SUM(s.units), 0) AS units
    FROM state_weeks w LEFT JOIN sales s USING (store_id, product_id, week)
    GROUP BY ALL
),
normal AS (
    SELECT p.store_id, p.product_id,
           ANY_VALUE(pw.last_week - pw.first_week + 1) - COALESCE(ANY_VALUE(x.weeks), 0) AS normal_weeks,
           ANY_VALUE(t.units) - COALESCE(ANY_VALUE(x.units), 0)                          AS normal_units
    FROM pairs p
    JOIN product_weeks pw USING (product_id)
    JOIN (SELECT store_id, product_id, SUM(units) AS units FROM sales GROUP BY ALL) t USING (store_id, product_id)
    LEFT JOIN (SELECT store_id, product_id, SUM(weeks) AS weeks, SUM(units) AS units
               FROM special GROUP BY ALL) x USING (store_id, product_id)
    GROUP BY p.store_id, p.product_id
),
all_states AS (
    SELECT * FROM special
    UNION ALL
    SELECT store_id, product_id, 'any_promo', SUM(weeks), SUM(units)
    FROM special WHERE state <> 'after_promo' GROUP BY store_id, product_id
)
SELECT n.store_id, n.product_id, a.state, a.weeks, a.units, n.normal_weeks, n.normal_units
FROM normal n LEFT JOIN all_states a USING (store_id, product_id);

CREATE OR REPLACE TABLE mart_promo_product AS
SELECT
    c.category,
    c.brand,
    product_id,
    s.state,
    COUNT(*)                                                      AS stores,
    SUM(weeks)                                                    AS state_weeks,
    SUM(units)                                                    AS state_units,
    SUM(normal_weeks)                                             AS normal_weeks,
    SUM(normal_units)                                             AS normal_units,
    SUM(units * normal_weeks / (weeks + normal_weeks))            AS state_term,
    SUM(normal_units * weeks / (weeks + normal_weeks))            AS normal_term
FROM promo_pair_states s
JOIN clean_products c USING (product_id)
WHERE state IS NOT NULL AND normal_weeks > 0
GROUP BY ALL;
