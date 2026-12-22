-- checks.sql
-- Data tests run after every build. Each row is one check; the pipeline stops if any fails.

SELECT 'no purchase rows lost or duplicated by cleaning' AS check_name,
       (SELECT COUNT(*) FROM clean_transactions)
         = (SELECT COUNT(*) FROM stg_transactions WHERE product_id IN (SELECT product_id FROM clean_products)) AS passed,
       (SELECT COUNT(*) FROM clean_transactions) || ' rows' AS detail
UNION ALL
SELECT 'FMCG sales reconcile: rows = household table',
       (SELECT SUM(sales_value) FROM clean_transactions) = (SELECT SUM(sales) FROM household_days),
       'sales ' || (SELECT SUM(sales) FROM household_days)
UNION ALL
SELECT 'all sales in 2017 and full weeks have 7 days',
       (SELECT MIN(sale_date) >= DATE '2017-01-01' AND MAX(sale_date) <= DATE '2017-12-31' FROM clean_transactions)
         AND (SELECT COUNT(*) FROM (SELECT week FROM clean_transactions WHERE week BETWEEN 2 AND 52
                                    GROUP BY week HAVING COUNT(DISTINCT sale_date) <> 7)) = 0,
       (SELECT COUNT(DISTINCT week) FROM clean_transactions) || ' weeks'
UNION ALL
SELECT 'one row per campaign and household',
       COUNT(*) = COUNT(DISTINCT (campaign_id, household_id))
         AND COUNT(*) = COUNT(DISTINCT campaign_id) * (SELECT COUNT(*) FROM clean_households),
       COUNT(*) || ' rows'
FROM mart_campaign_households
UNION ALL
SELECT 'comparison households have no campaign in the period',
       COUNT(*) = 0,
       COUNT(*) || ' overlaps'
FROM mart_campaign_households m
JOIN mart_campaigns c USING (campaign_id)
JOIN stg_campaign_households ch ON ch.household_id = m.household_id
JOIN stg_campaigns o ON o.campaign_id = ch.campaign_id
WHERE NOT m.is_recipient AND NOT m.has_other_campaign
  AND o.start_date <= c.end_date AND o.end_date >= c.start_date - 112
UNION ALL
SELECT 'campaign period sales reconcile with purchase rows',
       MAX(ABS(mart_sales - row_sales)) < 0.01,
       COUNT(*) || ' campaigns'
FROM (
    SELECT c.campaign_id,
           (SELECT SUM(m.campaign_weekly_sales) * c.days / 7.0
            FROM mart_campaign_households m WHERE m.campaign_id = c.campaign_id) AS mart_sales,
           (SELECT SUM(t.sales_value)
            FROM clean_transactions t WHERE t.sale_date BETWEEN c.start_date AND c.end_date) AS row_sales
    FROM mart_campaigns c WHERE c.has_full_baseline
)
UNION ALL
SELECT 'coupons used by recipients inside the campaign dates',
       COUNT(*) FILTER (WHERE h.household_id IS NULL OR r.redemption_date NOT BETWEEN c.start_date AND c.end_date) = 0,
       COUNT(*) || ' coupons'
FROM stg_redemptions r
JOIN stg_campaigns c USING (campaign_id)
LEFT JOIN stg_campaign_households h USING (campaign_id, household_id)
UNION ALL
SELECT 'promo units reconcile with purchase rows',
       (SELECT SUM(units) FROM promo_pair_states WHERE state IN ('any_promo', 'after_promo'))
         + (SELECT SUM(normal_units) FROM (SELECT DISTINCT store_id, product_id, normal_units FROM promo_pair_states))
         = (SELECT SUM(quantity) FROM clean_transactions JOIN clean_promo_stores USING (store_id) WHERE week > 1),
       (SELECT COUNT(DISTINCT (store_id, product_id)) FROM promo_pair_states) || ' product-store pairs'
UNION ALL
SELECT 'no negative number of normal weeks',
       MIN(normal_weeks) >= 0 AND MIN(normal_units) >= 0,
       'minimum ' || MIN(normal_weeks)
FROM promo_pair_states;
