-- Now before moving to Power BI for further analysis and visualization, we'll conduct an EDA (Exploratory Data Analysis) on the data to get a better understanding.

-- Even though we've already done it right after loading the data, we'll check for duplicated records just to make sure.
-- Starting with orders and shipments table.
SELECT 
COUNT(*) AS total_records,
COUNT(order_id) AS non_null_orders,
SUM(CASE WHEN order_yearmonth IS NULL THEN 1 ELSE 0 END) AS missing_order_ym,
SUM(CASE WHEN warehouse_country IS NULL THEN 1 ELSE 0 END) AS missing_warehouse_country,
SUM(CASE WHEN order_quantity IS NULL THEN 1 ELSE 0 END) AS missing_qtty,
SUM(CASE WHEN gross_sales IS NULL THEN 1 ELSE 0 END) AS missing_sales,
SUM(CASE WHEN profit IS NULL THEN 1 ELSE 0 END) AS missing_profit
FROM fact_orders_and_shipments;

-- One more time checking for duplicated records with window function to make sure. It should return no records.
WITH row_dupl AS (
    SELECT *, ROW_NUMBER() 
    OVER (PARTITION BY order_item_id, order_id, order_yearmonth,
    order_date, order_time, order_quantity, shipment_date,
    shipment_mode, shipment_days_scheduled, warehouse_country,
    gross_sales, profit, discount_percent, customer_key, product_id
    ORDER BY order_item_id) AS rownr
FROM fact_orders_and_shipments
)
SELECT *
FROM row_dupl
WHERE rownr > 1;

-- Checking for distinct values in categorical "warehouse country" columns to understand the data better.
SELECT DISTINCT warehouse_country
FROM fact_orders_and_shipments;

SELECT DISTINCT shipment_mode, shipment_days_scheduled
FROM fact_orders_and_shipments;

-- Sanity-checking the numerical metrics.
SELECT 
MIN(gross_sales) AS min_sales,
MAX(gross_sales) AS max_sales,
AVG(gross_sales) AS avg_sales,
MIN(discount_percent) AS min_discount,
MAX(discount_percent) AS max_discount,
MIN(profit) AS min_profit,
MAX(profit) AS max_profit,
AVG(profit) AS avg_profit,
SUM(CASE WHEN gross_sales < 0 THEN 1 ELSE 0 END) AS impossible_sales_count,
SUM(CASE WHEN discount_percent < 0 THEN 1 ELSE 0 END) AS minus_discount_orders_count,
SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS unprofitable_orders_count,
SUM(CASE WHEN order_quantity < 0 THEN 1 ELSE 0 END) AS impossible_quantity_count,
MIN(order_quantity) AS min_qtty,
MAX(order_quantity) AS max_qtty,
PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY order_quantity ASC) AS median_quantity -- No partial goods, median is better than average here.
FROM fact_orders_and_shipments;

-- Now, we're going to do some date intelligence analysis. 
-- Order date is decided to be the reference date for start of the delivery.
-- There are no invalid/impossible values in delivery days.
-- It's been informed that there are some outlier values in delivery days - ranging up until almost 1000 days.
-- They have to stay out of our date analysis - stakeholders advise they are errorous values and appropriate total days should be maximum 60 days. 

SELECT
EXTRACT(YEAR FROM order_date) AS year,
CASE
    WHEN (shipment_date - order_date) < 0 THEN 'Invalid'
    WHEN (shipment_date - order_date) <= 10 THEN '0-10'
    WHEN (shipment_date - order_date) <= 20 THEN '11-20'
    WHEN (shipment_date - order_date) <= 30 THEN '21-30'
    WHEN (shipment_date - order_date) <= 40 THEN '31-40'
    WHEN (shipment_date - order_date) <= 50 THEN '41-50'
    WHEN (shipment_date - order_date) <= 60 THEN '51-60'
    ELSE 'Error/Outlier'
END AS delivery_days_bins,
COUNT(*)
FROM fact_orders_and_shipments
GROUP BY 1, 2
ORDER BY 1, 2;

-- We're losing about 6% of our data as seen below (total count is 30871 rows)
-- But in order to prevent our analysis from distortion due to extreme values, we have to keep them out when analyzing dates. 
SELECT COUNT(*)
FROM fact_orders_and_shipments
WHERE (shipment_date - order_date) BETWEEN 0 AND 60;

-- Sanity checking order year-month column to see if it exactly matches with order_date column.
SELECT 
order_yearmonth,
EXTRACT(YEAR FROM order_date) AS year,
EXTRACT(MONTH FROM order_date) AS month,
COUNT(*)
FROM fact_orders_and_shipments
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;

-- Analyzing the delivery durations per shipment mode. 
-- As we can see from below query shipment_mode allocations for orders and scheduled days for each,
-- does not make so much sense. The company should redesign the shipment modes/segmentations and schedules to 
-- make it more meaningful, realistic in terms of inclusivity of possible scenarios.
-- Even though "median delivery days" is matching with the scheduled days, the average delivery days is way higher than the scheduled days.
-- The number of delayed shipments is also very high, which is a sign of inefficiency in the supply chain.
SELECT 
shipment_mode,
shipment_days_scheduled,
AVG(shipment_date - order_date) AS avg_actual_days,
PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (shipment_date - order_date) ASC) AS median_delivery_days,
MAX(shipment_date - order_date) AS worst_case_delay_days,
SUM(CASE WHEN (shipment_date - order_date) > shipment_days_scheduled THEN 1 END) AS total_delayed_shipments
FROM fact_orders_and_shipments
WHERE (shipment_date - order_date) BETWEEN 0 AND 60
GROUP BY 1, 2
ORDER BY 2, 1;

-- 40% of the company's deliveries are delayed compared to scheduled days. 
-- This, once again, highlights the the problem mentioned above. 
-- But the shipments looks so ineffective that it cannot be the only reason. The company should reevalute their shipment methods,
-- and overall supply chain structure. 
-- Only two warehouses in America is not sufficient for a globally active business.
-- Plus, it seems the company is also having difficulties in holding clear and concise shipment records.
-- I'd suggest them to keep the records of the shipments in a separate table with its own dimensions and attributes.
SELECT ROUND(
(SUM(CASE WHEN (shipment_date - order_date) > shipment_days_scheduled THEN 1 END)::NUMERIC 
/ COUNT(*) * 100)::NUMERIC, 2) AS total_delayed_vs_total_count_ratio
FROM fact_orders_and_shipments
WHERE (shipment_date - order_date) BETWEEN 0 AND 60;

-- Below is a query to check average durations of shipments per warehouse/destination pairs. 
SELECT 
warehouse_country,
customer_country,
AVG(shipment_days_scheduled) AS avg_scheduled_days,
AVG(shipment_date - order_date) AS avg_delivery_days
FROM fact_orders_and_shipments os
JOIN dim_customers c USING (customer_key)
WHERE (shipment_date - order_date) BETWEEN 0 AND 60
GROUP BY 1, 2
ORDER BY 1, 2

-- Below query shows that "product category" does not make any sense when segmenting. It's just crowding.
-- So, we'll consider only department/product hierarchy. 
-- We'd advise to redesign the categorization as well. 
SELECT product_department, 
product_category,
COUNT(*)
FROM dim_products
GROUP BY 1, 2
ORDER BY 1, 2;

WITH top_10_prod AS (
-- top 10 products per sales with avg profit and ttl qtty sold. 
SELECT product_id, 
SUM(gross_sales) AS total_sales,
AVG(profit) AS avg_profit,
AVG(discount_percent) AS avg_disc, -- disc percent is almost equal at all groupings, therefore not really explains much.
SUM(order_quantity) AS total_qtty_sold
FROM fact_orders_and_shipments os
GROUP BY 1
ORDER BY 2 DESC
LIMIT 10
)
-- top 10 products are equal to 92% of the total sales.
SELECT ROUND(( SUM(total_sales) / (SELECT SUM(gross_sales) FROM fact_orders_and_shipments) * 100 ), 2) AS top10_pct_in_whole
FROM top_10_prod;

-- top 10 sales per customer
SELECT customer_id,
SUM(gross_sales) AS total_sales
FROM fact_orders_and_shipments os
LEFT JOIN dim_customers c ON c.customer_key = os.customer_key
GROUP BY 1
ORDER BY 2 DESC
LIMIT 10;

-- sales, profit and qtty per markets
SELECT customer_market,
SUM(gross_sales) AS total_sales,
AVG(profit) AS avg_profit,
SUM(order_quantity) AS total_qtty
FROM fact_orders_and_shipments os
LEFT JOIN dim_customers c ON c.customer_key = os.customer_key
GROUP BY 1
ORDER BY 2 DESC;

-- These two queries are explaining why the company has located their two warehouses in Americas
-- and also why it is struggling with the timely deliveries overall. 
-- The second most sales has been realized in Europe market(number one in the average profitability), following it, we have Pacific-Asia. 
-- Diving deeper into the region-wise, the picture is getting clearer, we have 3 European region in the top 5 regions per sales. 
-- While we're suggesting the company to reconsider their transportation modes and efficiency, 
-- We also highly encourage them to place another warehouse facility near the European region. 
-- Considering the geographical and cost-related reasons, it would be good choice to open the next warehouse in Türkiye or a hub point in the Western Europe.
SELECT customer_region,
SUM(gross_sales) AS total_sales
FROM fact_orders_and_shipments os
LEFT JOIN dim_customers c ON c.customer_key = os.customer_key
GROUP BY 1
ORDER BY 2 DESC;

-- Running total of sales per month within each year. 
-- Better to visualize it in Power BI.
SELECT
year,
order_yearmonth,
SUM(monthly_sales) OVER (PARTITION BY year ORDER BY order_yearmonth) AS running_total_sales
FROM (
SELECT
EXTRACT(YEAR FROM order_date) AS year,
order_yearmonth,
SUM(gross_sales) AS monthly_sales
FROM fact_orders_and_shipments
GROUP BY 1, 2
ORDER BY 1, 2
) AS sub
ORDER BY 1, 2;

-- Analysis of total ordered quantities vs stock levels per product and per month.
WITH ordered_vs_stock AS (
SELECT 
order_yearmonth AS ym,
os.product_id AS p_id,
SUM(order_quantity) AS ttl_qtty_sold_per_prod_per_month,
MAX(warehouse_inventory) AS stock_level_per_prod_per_month,
(SUM(order_quantity) - MAX(warehouse_inventory)) AS inventory_gap_per_prod_per_month
FROM fact_orders_and_shipments os
JOIN fact_inventory inv 
ON os.product_id = inv.product_id 
AND os.order_yearmonth = inv.year_month
GROUP BY 1, 2
ORDER BY 1, 2
)
SELECT ym,
SUM(ttl_qtty_sold_per_prod_per_month) AS ttl_qtty_per_month,
SUM(stock_level_per_prod_per_month) AS ttl_stock_per_month,
SUM(inventory_gap_per_prod_per_month::NUMERIC) AS inventory_gap_per_month -- positive if sales exceeded the available inventory and negative if vice versa
FROM ordered_vs_stock
GROUP BY 1
ORDER BY 1;
-- Some months are really high in sales and inventory availability and can be very valotile.
-- Diving deep into product by product level, we can understand some products are highly active (check p_id 74 and 75 as example).
-- Seasonality can be observed but better check it when visualizing on Power BI.

-- This was pre-EDA to get a general sense of the data. 
-- We'll do the final analysis in a visualization tool (Power BI) before reaching to conclusions.