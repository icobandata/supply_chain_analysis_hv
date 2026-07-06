# End-to-End Supply Chain Analytics & Warehouse Placement Optimization

<table align="center" width="100%">
  <tr>
    <td width="30%" align="center" valign="middle">
      <img src="assets/heightenville_logo.png" alt="Company Logo" width="200"/>
    </td>
    <td width="60%" valign="top">
      <h3>Background</h3>
      <p>
      Heightenville Brothers Distribution Co. is a U.S.-based company, selling wide range of products globally. The company is immature in data management and struggles to find the bottlenecks in this messy environment. They also want to find out why they face challenges with inventory management and shipments, and which markets are the driver of their business and which products they need to focus on.
      </p>
      <p>
        With this project, we'll bring a sufficient structure to make the company's data more organized and accessible, and provide a report of their past performance at praticularly "shipment, product, inventory and market"-levels, Then, we'll finalize with an optimization model to decide where to place the new warehouse.
      </p>
    </td>
  </tr>
</table>

##  Project Architecture & Workflow

* **Data Engineering, Cleaning & EDA:** `SQL`
* **Data Visualization:** `Power BI`
* **Optimal Warehouse Placement Model:** `PuLP-Python`

The analytics pipeline consists of four phases:

*For Phases 1–2, see the SQL files. For the interactive dashboard, download the Power BI file [here](heightenville_pbi_dashboard.pbix). For the warehouse selection model, see the `.ipynb` file.*

**1. Data Engineering & Cleaning:** Built product and customer dimension tables, created a customer surrogate key, established table relationships, reduced redundancy by consolidating columns, and cleaned inconsistent data in SQL.  
**2. Exploratory Data Analysis (EDA):** Performed data validation to identify invalid and implausible values, calculated shipment, product, inventory, and customer metrics. Explored patterns before data visualization in Power BI.  
**3. Data Visualization & Interactive Dashboard:** Translated some analyses in SQL into Power BI by developing an interactive dashboard showing core metrics, a product Pareto chart, a warehouse–destination delay matrix, inventory health charts, a customer location map, and year slicers for dynamic filtering.  
**4. Warehouse Placement Model:** Conducted prescriptive analysis by developing an optimization model in PuLP to recommend the optimal warehouse location (Amsterdam or Istanbul) by defining decision variables, objective function, and operational constraints.

## Key Insights

* The company maintained highly stable revenue and profit over the 3 year period, generating **$6.18M in revenue** and **$3.32M in profit** at a **53.7% profit margin** across **66K units sold**.
* Commercial risk is high; **top 10 products generate 92% of total revenue**, leaving the remaining 103 products in the portfolio severely underutilized and causing extreme dependency to those top 10.
* **Europe market is second to LATAM with only 0.30% difference**, while netting the highest Average Order Value ($207.34) and Average Profit ($110.62). Together with LATAM, these top two regions drive **58.16% of total revenue**. The company certainly needs **a new warehouse near or inside Europe**.
* Operationally, **39.8% of all shipments are delayed**, with an alarmingly high baseline delay rate of 35% to 45% distributed across nearly all warehouse to customer routes. Plus, considering over 28K shipments are successfully completed within 10 days and **6% outlier rate (60+ days)**; all of these points to **data quality, logging and tracking errors** rather than supply chain failures.
* **Proximity fails to bring speed**; the USA warehouse suffers from a 42.98% delay rate to the West of the USA compared to Puerto Rico's 33.26%, signaling severe domestic bottlenecks but again, we need to keep in mind that it might be related to data quality issues as well.
* **Shipment mode segmentation does not make sense** and far from the company's reality. Along with data quality, there is also a scheduling problem with these segments connecting this to delays again.
* **The Bullwhip Effect**: While stock levels mostly follows demand at ~2K units/month, sometimes it goes severe month-over-month volatility, swinging aggressively between **stockouts (up to 819 units)** and heavy **deadstocks (down to -849 units)**.
* A critical cluster of **10–12 high-cost products are in the high-risk quadrant** —exceeding both a 5 day fulfillment window and a $1.20/unit inventory cost— requiring immediate action.

<table>
  <tr>
    <td><img src="assets/full_report.gif" width="790"></td>
  </tr>
</table>

<table>
  <tr>
    <td><img src="assets/erd_hv_pic.png" width="500"></td>
    <td><img src="assets/products.png" width="500"></td>
  </tr>
  <tr>
    <td><img src="assets/shipment_modes.png" width="500"></td>
    <td><img src="assets/markets.png" width="500"></td>
  </tr>
  <tr>
    <td><img src="assets/inventory.png" width="500"></td>
    <td><img src="assets/map.png" width="500"></td>
  </tr>
</table>

### Recommendations 

* What we have done with data initially was just a basic schema evolution. Data management systems need a restructuring and  data quality needs improvement. **Bad data inevitably results in wrong outcomes**. A data warehouse needs to be built for starters. A new fact_shipments table is needed along with improved fact_inventory table with warehouse dimension table. Details for costs for each product should be added to dim_products table. **These issues should be the top priority and needs a second analysis.**
* One thing is certain: Europe is the company's runner-up market. Our model suggests, the company needs to open the **new warehouse in Istanbul**, it is cost-effective and geographically close to both Europe and the company's emerging markets.
* **Reduce dependency on a few products**. Since such a large share of revenue comes from only ten items, disruptions in supply or demand for these products could significantly impact overall performance.
* Reevalute product categorization methods and diversify product portfolio.
* Reevaluate the shipment modes. **Consider renaming and rescheduling them according to the company's overall shipment success**. This will avoid giving "false promises" to the customers and prevent losing them. Plus, it allows more realistic overview for shipment performances.
* Leave old-school inventory tracking and bring in **demand sensing tools and systems** to catch the demand shifts earlier. Inventory management problems again links to the primary problem: data quality and tracking.

---

## Some Technical Details (*For full scripts with explanatory notes, please refer to relative files*)

### Data Preperation

* Data was provided in CSV format, loaded into staging tables in a PostgreSQL database, and all columns were initially defined as `TEXT` to prevent loading errors.
* After several reviews, dimension tables for products and customers, along with a separate inventory fact table, were decided to be created to normalize the dataset and minimize redundancy in the main fact table (orders_and_shipments).
* A small number of product names in the inventory and fulfillment tables did not exist in the orders_and_shipments table. Normally, it would require more sophisticated approach for cleaning and standardizing product names, such as using fuzzy matching techniques but these records were just identified and deleted here since it is not worth the effort to clean them up.

```SQL
DELETE FROM staging_inventory
WHERE product_name NOT IN (SELECT product_name FROM staging_orders_and_shipments);

DELETE FROM staging_fulfillment
WHERE product_name NOT IN (SELECT product_name FROM staging_orders_and_shipments);
```

* The first dimension table was created for products by adding a `product_id` column as the `PRIMARY KEY`.
* Unique product definition pairs were loaded into the new dimension table from the fact table. A corresponding product_id column was then added to the fact tables, matching each record with the dimension table. Then, unnecessary columns were dropped from the fact table, achieving reduced data redundancy and saved memory in the database.
* The same was done with customer table with a different method but before that, `customer_country` column required some data cleaning. 

```SQL
-- I got assistance from AI for the RegEx pattern and the function's arguments. 
UPDATE staging_orders_and_shipments
SET customer_country = REGEXP_REPLACE(customer_country, '[^a-zA-Z0-9 .,]', '', 'g')
WHERE customer_country ~* '[^a-zA-Z0-9 .,]';
```

* After the cleaning was completed, a `dim_customer` table needed to be built but there was a problem with customer's locations as one customer could be in different countries. So, two options were considered: creating a separate geography dimension table for additional normalization or a surrogate key (`customer_key`) for each unique customer information bundle could be created. The surrogate key approach was selected because it required less implementation effort while still allowing further normalization in the future.

```SQL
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
```
* Then, the shipment modes were updated with more meaningful classification but it still did not fix the classification issue. Turns out it was related to a depper scheduling problem. 
* Missing values in the `discount_percent` column were imputed by replacing "-" values with zeros.
* Two new date columns were created for order and shipment by combining seperated date informations into one and the originals were dropped since they were not necessary anymore. This again reduced redundancy and created two date columns for date-intelligence calculations.  

```SQL
ALTER TABLE staging_orders_and_shipments
ADD COLUMN order_date DATE;

ALTER TABLE staging_orders_and_shipments
ADD COLUMN shipment_date DATE;

UPDATE staging_orders_and_shipments
SET order_date = MAKE_DATE(order_year::INT, order_month::INT, order_day::INT);

UPDATE staging_orders_and_shipments
SET shipment_date = MAKE_DATE(shipment_year::INT, shipment_month::INT, shipment_day::INT);
```
* Tables were then renamed, appropriate data types assigned, and foreign key relationships established.
* Further normalization could be performed, but the resulting schema can be considered sufficient for the scope of this analysis. 

### EDA 

* This phase focused on exploring the dataset before visualization and getting a sense of the data at hand. No conclusions were made but some brainstorming and sanity checking simultaneously.
* Duplicated records were checked using a window function:

```SQL
-- Below returned no records.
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
```
* Min, max and average values were examined for all numeric columns.
* Delivery start day was considered as `order_date` while delivery completion was considered as `shipment_date`. Based on domain knowledge, deliveries exceeding 60 days were considered either outliers or errors, so those records will be excluded from further analyses.

```SQL
-- We bucketed the delivery days and counted the number of shipments for each.
-- There were many outliers.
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
```
* The `order_yearmonth` column was verified against the actual year and month values and was found to be consistent.
* Shipment modes were analyzed by comparing average delivery durations vs. scheduled delivery days. Since delivery times were highly right skewed, median values were also checked and generally matched with scheduled days. However, remaining inconsistencies pointed out possible data quality issues again.
* Revenue was analyzed at the product-level using a CTE, showing that approximately 92% of total revenue was generated by the top 10 products.

```SQL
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
```

* Top customers were identified at the individual, regional, and market levels using basic SELECT statements.
* Monthly running totals were calculated using window functions and subqueries and inventory levels and inventory gaps were analyzed with a CTE.

### Visualizing in Power BI

* The PostgreSQL database was connected to Power BI using Import mode because regular data refreshes were not necessary for the scope of this analysis. If required, DirectQuery could be used instead to set scheduled dashboard updates.
* All our relationships were loaded with the data automatically, requiring only minor formatting adjustments on columns.
* A `dim_date` table was created and connected to `fact_orders_and_shipments`, along with a `dim_ym` table linked to both fact tables.
* A `delivery_bins` calculated column was created in the `fact_orders_and_shipments` table using Power Query.
* Some key measures were calculated using DAX to support the visualizations:
`% of Delayed Shipments`, `Average Order Value`, `Average Profit`, `Average Shipment Days`, `Cumulative %`, `Deadstock`, `MoM Change %`, `Number of Shipments`, `Profit Margin`, `Revenue YTD`, `Stockout`, `Total Inventory Gap`, `Total Profit`, `Total Quantity Sold`, `Total Revenue`, `Total Stock Level`

* Important DAX scripts:

```TEXT
% of Delayed Shipments = 
VAR DelayedShipments = 
    COUNTROWS(
        FILTER(
            fact_orders_and_shipments, 
            fact_orders_and_shipments[delivery_days] > fact_orders_and_shipments[shipment_days_scheduled]
            && fact_orders_and_shipments[delivery_days] <= 60
        )
    )
VAR TotalShipmentsFiltered = 
    CALCULATE(
        [Number of Shipments],
        fact_orders_and_shipments[delivery_days] <= 60
    )
RETURN
    DIVIDE(
        DelayedShipments,
        TotalShipmentsFiltered,
        0
      )
```

* Below `Cumulative %` measure was developed with assistance from AI.

```TEXT
Cumulative % = 
VAR VisibleProduct = SELECTEDVALUE(dim_products[product_name])

-- 1. Calculate the grand total of ALL sales across every single product in the database
VAR TotalSalesAllProducts = 
    CALCULATE(
        [Total Revenue], 
        ALL(dim_products[product_name])
    )

-- 2. Find the sales amount of the current product in the visual loop
VAR CurrentSales = [Total Revenue]

-- 3. Calculate the running total of all products that have higher or equal sales than the current one
VAR RunningTotal = 
    CALCULATE(
        [Total Revenue],
        FILTER(
            ALL(dim_products[product_name]),
            [Total Revenue] >= CurrentSales
        )
    )

RETURN
    IF(
        ISINSCOPE(dim_products[product_name]) && NOT(ISBLANK(CurrentSales)),
        DIVIDE(RunningTotal, TotalSalesAllProducts),
        BLANK()
    )

```
* AI assistance was also used to get visualization ideas for fulfillment days and inventory unit cost, resulting in the use of a scatter plot. Aside from those suggestions and minor interface related questions (such as removing gridlines etc), the dashboard design and implementation were completed independently.

* Final formatting was completed with the visuals' small details like titles, subtitles and axis settings, overall page layout and the slicers for interactive filtering and set a consistent font type, font size and a theme for the whole dashboard. 

### Optimal Warehouse Placement Model 

* European regional demand data was extracted from SQL by aggregating total quantities sold, rounding values to the nearest thousand, and importing the results into Python.
* The demand was intentionally prepared like this to have a room for future scalibity and service to emerging markets.
* Hypothetical fixed and variable costs were assigned to the two candidate warehouse locations, Amsterdam and Istanbul, then the optimization objective function was defined.
* AI assistance was used while defining constraints, and the resulting model was reviewed if it was reasonable before execution.
* Then, the outcome was as below and the model chose Istanbul Hub as optimal new warehouse location. 
```TEXT
Optimization Status: Optimal
Minimum Projected Total Cost: $488,600.00

--- Strategic Decision Recommendation ---
BUILD: Istanbul_Hub (Fixed Cost: $400,000)
REJECT: Amsterdam_Hub
```
---






