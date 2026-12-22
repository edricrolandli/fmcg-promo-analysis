-- 02_cleaning.sql
-- Apply the cleaning decisions documented in docs/cleaning_log.md.
-- Each decision is tagged [C1]..[C7] so it can be traced back to the log.

-- [C2] FMCG scope: remove fuel, miscellaneous codes (gift cards, unclassified fuel), coupon lines
--      and products that are missing from the product table.
CREATE OR REPLACE TABLE clean_products AS
SELECT
    product_id,
    department,
    brand,
    COALESCE(product_category, 'UNKNOWN') AS category
FROM stg_products
WHERE department NOT IN ('FUEL', 'MISCELLANEOUS', 'COUPON')
  AND COALESCE(product_category, '') <> 'COUPON/MISC ITEMS';

CREATE OR REPLACE TABLE clean_transactions AS
SELECT
    t.household_id,
    t.store_id,
    t.basket_id,
    t.product_id,
    p.department,
    p.category,
    p.brand,
    t.quantity,
    t.sales_value,
    t.retail_disc > 0          AS is_discounted,
    t.week,
    CAST(t.sold_at AS DATE)    AS sale_date
FROM stg_transactions t
JOIN clean_products p USING (product_id);

-- [C3] All 2,469 households stay in the household list, including those with no FMCG purchase,
--      so that zero spending counts as zero and not as missing.
CREATE OR REPLACE TABLE clean_households AS
SELECT DISTINCT household_id FROM stg_transactions;

-- [C4] The coupon table repeats some rows; keep one row per campaign and product.
CREATE OR REPLACE TABLE clean_campaign_products AS
SELECT DISTINCT campaign_id, product_id FROM stg_coupons;

-- [C5] One row per product, store and week, even if the product had two placements.
-- [C6] Week 1 has only one day, so it is not used for weekly promo comparisons.
CREATE OR REPLACE TABLE clean_promo_weeks AS
SELECT
    store_id,
    product_id,
    week,
    BOOL_OR(display_location <> '0') AS on_display,
    BOOL_OR(mailer_location <> '0')  AS in_mailer
FROM stg_promotions
JOIN clean_products USING (product_id)
WHERE week > 1
GROUP BY ALL;

-- [C7] Stores with promo records in every week from 2 to 53. In the other stores, a week without
--      records could be a gap in the data and not a week without promos.
CREATE OR REPLACE TABLE clean_promo_stores AS
SELECT store_id
FROM clean_promo_weeks
GROUP BY store_id
HAVING COUNT(DISTINCT week) = 52;
