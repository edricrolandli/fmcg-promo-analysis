-- 01_staging.sql
-- Load the Parquet files used in this project with explicit types.
-- No business logic here: only typing and renaming, one staging table per source file.
-- (The demographics file is not used; it covers only 801 of the 2,469 households.)

-- [C1] Timestamps are stored in UTC; stores are in US Eastern time.
CREATE OR REPLACE TABLE stg_transactions AS
SELECT
    household_id,
    store_id,
    basket_id,
    product_id,
    CAST(quantity AS INTEGER)               AS quantity,
    CAST(sales_value AS DECIMAL(12, 2))     AS sales_value,
    CAST(retail_disc AS DECIMAL(12, 2))     AS retail_disc,
    CAST(coupon_disc AS DECIMAL(12, 2))     AS coupon_disc,
    CAST(week AS INTEGER)                   AS week,
    transaction_timestamp AT TIME ZONE 'UTC' AT TIME ZONE 'America/New_York' AS sold_at
FROM 'data/raw/transactions.parquet';

CREATE OR REPLACE TABLE stg_products AS
SELECT product_id, manufacturer_id, department, brand, product_category, product_type
FROM 'data/raw/products.parquet';

CREATE OR REPLACE TABLE stg_campaigns AS
SELECT
    campaign_id,
    campaign_type,
    CAST(start_date AS DATE) AS start_date,
    CAST(end_date AS DATE)   AS end_date
FROM 'data/raw/campaign_descriptions.parquet';

CREATE OR REPLACE TABLE stg_campaign_households AS
SELECT campaign_id, household_id
FROM 'data/raw/campaigns.parquet';

CREATE OR REPLACE TABLE stg_coupons AS
SELECT campaign_id, coupon_upc, product_id
FROM 'data/raw/coupons.parquet';

CREATE OR REPLACE TABLE stg_redemptions AS
SELECT campaign_id, household_id, coupon_upc, CAST(redemption_date AS DATE) AS redemption_date
FROM 'data/raw/coupon_redemptions.parquet';

CREATE OR REPLACE TABLE stg_promotions AS
SELECT store_id, product_id, CAST(week AS INTEGER) AS week, display_location, mailer_location
FROM 'data/raw/promotions.parquet';
