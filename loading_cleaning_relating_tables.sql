-- First creating staging tables for data loading before inserting into the main tables
-- Making sure to use TEXT data type for staging tables to avoid any issues during data loading,
-- and we will convert them to the appropriate types when inserting into the main tables.
CREATE TABLE staging_fulfillment (
    product_name TEXT,
    warehouse_order_fulfillment_days TEXT
);

CREATE TABLE staging_inventory (
    product_name TEXT,
    year_month TEXT,
    warehouse_inventory TEXT,
    inventory_cost_per_unit TEXT
);

CREATE TABLE staging_orders_and_shipments (
    order_id TEXT,
    order_item_id TEXT,
    order_yearmonth TEXT,
    order_year TEXT,
    order_month TEXT,
    order_day TEXT,
    order_time TEXT,
    order_quantity TEXT,
    product_department TEXT,
    product_category TEXT,
    product_name TEXT,
    customer_id TEXT,
    customer_market TEXT,
    customer_region TEXT,
    customer_country TEXT,
    warehouse_country TEXT,
    shipment_year TEXT,
    shipment_month TEXT,
    shipment_day TEXT,
    shipment_mode TEXT,
    shipment_days_scheduled TEXT,
    gross_sales TEXT,
    discount_percent TEXT,
    profit TEXT
);

-- Now load data from CSV files into the staging tables
COPY staging_fulfillment FROM 'C:\Users\ibrah\Projects\supply_chain_1\sc_dataset\fulfillment.csv' 
DELIMITER ',' CSV HEADER;

COPY staging_inventory FROM 'C:\Users\ibrah\Projects\supply_chain_1\sc_dataset\inventory.csv' 
DELIMITER ',' CSV HEADER;

COPY staging_orders_and_shipments FROM 'C:\Users\ibrah\Projects\supply_chain_1\sc_dataset\orders_and_shipments.csv' 
DELIMITER ',' CSV HEADER;


-- After investigation, we decided to create dimension tables for products, customers, and a seperate fact table for inventory 
-- to normalize the data and minimize redundancy in the main fact table (orders_and_shipments).

-- After checking inconsistencies in product names across the three staging tables, 
-- we found that there are some product names in the inventory and fulfillment tables that do not exist in the orders_and_shipments table. 
-- Normally, we would use some sophisticated approach for cleaning and standardizing product names, such as using fuzzy matching techniques. 
-- We will just identify and delete the records with inconsistent product names here since they are relatively small in number and it is not worth the effort to clean them up.

DELETE FROM staging_inventory
WHERE product_name NOT IN (SELECT product_name FROM staging_orders_and_shipments);

DELETE FROM staging_fulfillment
WHERE product_name NOT IN (SELECT product_name FROM staging_orders_and_shipments);


-- Creating dimension table for products with product_id as primary key and other attributes related to products.
CREATE TABLE dim_products (
    product_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_name VARCHAR(250),
    product_category VARCHAR(250),
    product_department VARCHAR(250)
);

-- Inserting distinct product names, categories, and departments into the products table.
INSERT INTO dim_products (
    product_name,
    product_category,
    product_department
)
SELECT DISTINCT product_name, product_category, product_department
FROM staging_orders_and_shipments
ORDER BY 1, 2, 3;

-- Adding product_id column to the orders_and_shipments table.
ALTER TABLE staging_orders_and_shipments
ADD COLUMN product_id INT;


UPDATE staging_orders_and_shipments so
SET product_id = d.product_id
FROM dim_products d
WHERE so.product_name = d.product_name
  AND so.product_category = d.product_category
  AND so.product_department = d.product_department;

-- Dropping unncessary columns from the fact table after creating dim_products table.
ALTER TABLE staging_orders_and_shipments
DROP COLUMN product_name,
DROP COLUMN product_category,
DROP COLUMN product_department;

-- Further populating the products table with product fulfillment days from the fulfilllment table.
ALTER TABLE dim_products
ADD COLUMN warehouse_order_fulfillment_days NUMERIC(4, 2);

UPDATE dim_products d
SET warehouse_order_fulfillment_days = f.warehouse_order_fulfillment_days::NUMERIC
FROM staging_fulfillment f
WHERE f.product_name = d.product_name;

-- After populating the products table, we can drop the fulfillment table as it is no longer needed.
DROP TABLE staging_fulfillment;

-- Now, in order to stay consistent with the product_id column across the database, 
-- we will add the product_id column to the inventory table and populate it with the corresponding product_id from the products table.

ALTER TABLE staging_inventory
ADD COLUMN product_id INT;

UPDATE staging_inventory i
SET product_id = d.product_id
FROM dim_products d
WHERE i.product_name = d.product_name;

-- Dropping the product_name column from the inventory table as it is no longer needed.
ALTER TABLE staging_inventory
DROP COLUMN product_name;

/*
Logically, we should store warehouse country column at the inventory table with their related informations
with corresponding inventory levels. However, this information is currently stored in orders table 
and it creates ambiguity problem. Each product has only one record per year_month
But this is not the case on the orders_and_shipments table, which is very understandable
as a product can be ordered multiple times in a month. 
My recommendation would be storing warehouse country data in terms of monthly inventory. 
With that, we can analyze "inventory vs. order" per warehouse, therefore we'll be able to manage inventory at each warehouse accordingly. 
For this analysis, we'll leave warehouse country as it is.
*/

SELECT customer_id, customer_country, customer_region, customer_market, COUNT(*)
FROM staging_orders_and_shipments
GROUP BY 1, 2, 3, 4
ORDER BY 1, 2, 3, 4

-- After checking customer information as above, I have reached the conclusion that
-- with all the four column of each customer information, we can crate a surrogate key.
-- customer_id alone is not a key since each customer can have different location.
-- We will create a new "customer_key" column representing combinations of the four column. 
-- Then, we'll place this customer_key into our fact table. 
-- But first, we need to make some repairs to country column as we've spotted problems. 


-- These country records below needs fixing.
-- There are some special characters such as "?" and filled square symbol etc. (e.g. Per?, Dominican?Republic etc.)
SELECT DISTINCT customer_country
FROM staging_orders_and_shipments
WHERE customer_country ~* '[^a-zA-Z0-9 .,]';

-- Cleaning the customer_country column by removing any special characters and keeping only alphanumeric characters, spaces, commas, and periods
UPDATE staging_orders_and_shipments
SET customer_country = REGEXP_REPLACE(customer_country, '[^a-zA-Z0-9 .,]', '', 'g')
WHERE customer_country ~* '[^a-zA-Z0-9 .,]';

-- Now, imputing the column with appropriate values.
UPDATE staging_orders_and_shipments
SET customer_country = CASE WHEN customer_country = 'DominicanRepublic' THEN 'Dominican Republic'
            WHEN customer_country = 'Per' THEN 'Peru'
            WHEN customer_country = 'Benn' THEN 'Benin'
            WHEN customer_country = 'GuineaBissau' THEN 'Guinea Bissau'
            WHEN customer_country = 'Czech Republic Czechia' THEN 'Czechia'
            ELSE customer_country END

-- Creating new customer table with a surrogate key.
CREATE TABLE dim_customers (
    customer_key INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id INT,
    customer_country VARCHAR(50),
    customer_region VARCHAR(50),
    customer_market VARCHAR(50),
    CONSTRAINT uq_dim_customer
    UNIQUE (
        customer_id,
        customer_country,
        customer_region,
        customer_market
    )
);

-- Populating the new customer table with unique records
INSERT INTO dim_customers (
    customer_id,
    customer_country,
    customer_region,
    customer_market
)
SELECT DISTINCT
       customer_id::INT,
       customer_country,
       customer_region,
       customer_market
FROM staging_orders_and_shipments
ORDER BY 1;


-- Adding the new key to the fact table.
ALTER TABLE staging_orders_and_shipments
ADD COLUMN customer_key INT;

-- Populating the column with corresponding values
UPDATE staging_orders_and_shipments o
SET customer_key = c.customer_key
FROM dim_customers c
WHERE o.customer_id::INT = c.customer_id
  AND o.customer_country = c.customer_country
  AND o.customer_region  = c.customer_region
  AND o.customer_market  = c.customer_market;

-- Dropping the customer info columns from fact table as they are no longer needed.
ALTER TABLE staging_orders_and_shipments
DROP COLUMN customer_id,
DROP COLUMN customer_country,
DROP COLUMN customer_region,
DROP COLUMN customer_market;

-- We need to fix the shipment mode column since there is a discrepancy in the naming as seen with below query.
-- Shipments with 3 day schedule have named as "same day", which should be 1 day.
SELECT shipment_mode, AVG(shipment_days_scheduled::INT) AS scheduled_shipment_per_mode
FROM staging_orders_and_shipments
GROUP BY 1
ORDER BY 2;

-- Checking if there are different entries other than 4 categories.
SELECT COUNT(*)
FROM staging_orders_and_shipments
WHERE shipment_days_scheduled::INT > 4 OR shipment_days_scheduled::INT <= 0

-- Updating the shipment_mode column with meaningful categories.
UPDATE staging_orders_and_shipments
SET shipment_mode = ( CASE 
        WHEN shipment_days_scheduled = '1' THEN 'Same Day'
        WHEN shipment_days_scheduled = '2' THEN 'First Class'
        WHEN shipment_days_scheduled = '3' THEN 'Second Class'
        WHEN shipment_days_scheduled = '4' THEN 'Standard Class'
        END
)

-- Checking gross sales and profit columns for errors. None found
SELECT profit::NUMERIC, gross_sales::NUMERIC
FROM staging_orders_and_shipments
WHERE profit::NUMERIC < 0  OR gross_sales::NUMERIC < 0
ORDER BY 1 , 2 


-- Checking discount percent column for errors and
-- it has some values as '  -  ' which are either missing values or zeros that are not inserted correctly.
-- they will be treated as 0.00 for analysis purposes.

-- Imputating the column accordingly.
UPDATE staging_orders_and_shipments
SET discount_percent = (
CASE 
     WHEN discount_percent = '  -  ' THEN '0.00'
     ELSE discount_percent
 END
)

-- We'll now add new columns for order date and shipment date. 
-- Then, we'll drop the seperated year, month, day columns for each variable.
-- We'll leave order time out of this new order_date column to simplify calculations between the dates.

ALTER TABLE staging_orders_and_shipments
ADD COLUMN order_date DATE;

ALTER TABLE staging_orders_and_shipments
ADD COLUMN shipment_date DATE;

UPDATE staging_orders_and_shipments
SET order_date = MAKE_DATE(order_year::INT, order_month::INT, order_day::INT);

UPDATE staging_orders_and_shipments
SET shipment_date = MAKE_DATE(shipment_year::INT, shipment_month::INT, shipment_day::INT);

-- Dropping the columns (seperated date informations) that are no longer needed.
ALTER TABLE staging_orders_and_shipments
DROP COLUMN order_year,
DROP COLUMN order_month,
DROP COLUMN order_day,
DROP COLUMN shipment_year,
DROP COLUMN shipment_month,
DROP COLUMN shipment_day;

-- Every other column in fact tables have been checked over and everything looks normal. 
-- We'll not convert data types to appropriate ones for each column.
-- We'll then name the tables accordingly.

ALTER TABLE staging_orders_and_shipments
ALTER COLUMN order_id TYPE INT USING order_id::INT,
ALTER COLUMN order_item_id TYPE INT USING order_item_id::INT,
ALTER COLUMN order_yearmonth TYPE INT USING order_yearmonth::INT,
ALTER COLUMN order_time TYPE TIME USING order_time::TIME,
ALTER COLUMN order_quantity TYPE INT USING order_quantity::INT,
ALTER COLUMN shipment_mode TYPE VARCHAR(50) USING shipment_mode::VARCHAR(50),
ALTER COLUMN shipment_days_scheduled TYPE INT USING shipment_days_scheduled::INT,
ALTER COLUMN gross_sales TYPE NUMERIC(7, 2) USING gross_sales::NUMERIC(7, 2),
ALTER COLUMN discount_percent TYPE NUMERIC(4, 2) USING discount_percent::NUMERIC(4, 2),
ALTER COLUMN profit TYPE NUMERIC(7, 2) USING profit::NUMERIC(7, 2),
ALTER COLUMN warehouse_country TYPE VARCHAR(50) USING warehouse_country::VARCHAR(50);

ALTER TABLE staging_inventory
ALTER COLUMN year_month TYPE INT USING year_month::INT,
ALTER COLUMN warehouse_inventory TYPE INT USING warehouse_inventory::INT,
ALTER COLUMN inventory_cost_per_unit TYPE NUMERIC USING inventory_cost_per_unit::NUMERIC;

ALTER TABLE staging_orders_and_shipments RENAME TO fact_orders_and_shipments;
ALTER TABLE staging_inventory RENAME TO fact_inventory;

-- Checking if all the changes have been correctly applied.
SELECT table_name, column_name, data_type 
FROM information_schema.columns
WHERE table_name 
    IN ('fact_orders_and_shipments',
 'fact_inventory', 
 'dim_products', 
 'dim_customers')
ORDER BY table_name;

/* 
We could still normalize the tables further. 
Such as adding a geography/location table for customers table 
or product category and department tables, or a seperate shipments fact table with its dimensions.
and achieve a snowflake schema.
However for this analysis, the tables have been normalized enough to
form a type of star schema and minimize redundancy, which is the reqired state for this case.

We'll now set the primary and foreign key constraints to create relationships
and get the data ready for further analysis. 
We could've set more constraints to some other columns (NOT NULL, DEFAULT etc)
We could also create indexes on certain columns. 
but we'll leave the remaining parts as it is for now. 
*/

-- Setting relations in the database.
ALTER TABLE fact_orders_and_shipments
ADD PRIMARY KEY (order_item_id);

ALTER TABLE fact_orders_and_shipments
ADD CONSTRAINT fk_os_prod
FOREIGN KEY (product_id)
REFERENCES dim_products (product_id);

ALTER TABLE fact_orders_and_shipments
ADD CONSTRAINT fk_os_cust
FOREIGN KEY (customer_key)
REFERENCES dim_customers (customer_key);

ALTER TABLE fact_inventory
ADD CONSTRAINT fk_inv_prod
FOREIGN KEY (product_id)
REFERENCES dim_products (product_id);