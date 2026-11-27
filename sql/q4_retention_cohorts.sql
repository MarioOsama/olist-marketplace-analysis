-- =====================================================================
-- Q4. What share of customers buy more than once, and what does cohort
--     retention by first-purchase month look like?
--
-- THE TRAP: customer_id changes on every order. A "customer" here is
-- customer_unique_id (one real person). Using customer_id would make the
-- repeat rate exactly 0%.
--
-- Scope: delivered orders. Cohorts = month of a person's FIRST delivered
-- order, Jan 2017 – Aug 2018. Purchases after the first are counted up to
-- Aug 2018, so later cohorts have fewer months to show retention.
-- Patterns used: MIN() OVER (PARTITION BY) for first purchase,
-- month arithmetic with AGE/EXTRACT, LEAD for time-to-second-purchase,
-- FIRST_VALUE-style cohort size with a window over the cohort.
-- =====================================================================

DROP VIEW IF EXISTS q4_repeat_summary, q4_cohort_retention, q4_retention_curve;

CREATE VIEW q4_repeat_summary AS
WITH per_customer AS (
    SELECT customer_unique_id,
           COUNT(*)                     AS orders,
           -- Several orders placed on the SAME day are usually one basket
           -- split across sellers, not a return visit. Count distinct days too.
           COUNT(DISTINCT purchase_ts::date) AS purchase_days,
           SUM(revenue)                 AS revenue
    FROM order_facts
    GROUP BY customer_unique_id
),
gaps AS (
    -- Days between a customer's 1st and 2nd purchase (different days only)
    SELECT customer_unique_id,
           LEAD(purchase_date) OVER (PARTITION BY customer_unique_id ORDER BY purchase_date)
             - purchase_date AS days_to_next,
           ROW_NUMBER()    OVER (PARTITION BY customer_unique_id ORDER BY purchase_date) AS nth
    FROM (SELECT DISTINCT customer_unique_id, purchase_ts::date AS purchase_date FROM order_facts) d
)
SELECT COUNT(*)                                                           AS customers,
       COUNT(*) FILTER (WHERE orders >= 2)                                AS customers_2plus_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE orders >= 2) / COUNT(*), 2)   AS repeat_rate_orders_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE purchase_days >= 2) / COUNT(*), 2)
                                                                          AS repeat_rate_distinct_days_pct,
       ROUND(AVG(orders), 3)                                              AS avg_orders_per_customer,
       -- Revenue that came from repeat customers' 2nd+ orders is in the
       -- revenue of customers with 2+ orders; show their share of revenue:
       ROUND(100.0 * SUM(revenue) FILTER (WHERE orders >= 2) / SUM(revenue), 2)
                                                                          AS revenue_share_repeat_customers_pct,
       (SELECT PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY days_to_next)
          FROM gaps WHERE nth = 1 AND days_to_next IS NOT NULL)           AS median_days_to_2nd_purchase
FROM per_customer;


-- Long format: one row per (cohort, months since first purchase)
CREATE VIEW q4_cohort_retention AS
WITH firsts AS (
    SELECT customer_unique_id,
           purchase_month,
           MIN(purchase_month) OVER (PARTITION BY customer_unique_id) AS cohort_month
    FROM order_facts
),
activity AS (
    SELECT DISTINCT
           customer_unique_id,
           cohort_month,
           -- whole months between the cohort month and this purchase month
           (EXTRACT(YEAR  FROM AGE(purchase_month, cohort_month)) * 12
          + EXTRACT(MONTH FROM AGE(purchase_month, cohort_month)))::int AS month_number
    FROM firsts
    WHERE cohort_month BETWEEN '2017-01-01' AND '2018-08-01'
      AND purchase_month <= '2018-08-01'
),
counts AS (
    SELECT cohort_month, month_number, COUNT(*) AS active_customers
    FROM activity
    GROUP BY cohort_month, month_number
)
SELECT cohort_month,
       -- cohort size = customers active in month 0 of that cohort
       MAX(active_customers) FILTER (WHERE month_number = 0)
           OVER (PARTITION BY cohort_month)                            AS cohort_size,
       month_number,
       active_customers,
       ROUND(100.0 * active_customers
             / MAX(active_customers) FILTER (WHERE month_number = 0)
                 OVER (PARTITION BY cohort_month), 2)                  AS retention_pct
FROM counts
ORDER BY cohort_month, month_number;


-- Average retention curve across cohorts, weighted by cohort size.
-- Only cohorts old enough to have that month are included.
CREATE VIEW q4_retention_curve AS
SELECT month_number,
       COUNT(*)                                                   AS cohorts_included,
       SUM(cohort_size)                                           AS customers_in_cohorts,
       SUM(active_customers)                                      AS active_customers,
       ROUND(100.0 * SUM(active_customers) / SUM(cohort_size), 2) AS weighted_retention_pct
FROM q4_cohort_retention
WHERE month_number BETWEEN 1 AND 12
GROUP BY month_number
ORDER BY month_number;


SELECT * FROM q4_repeat_summary;
SELECT * FROM q4_retention_curve;
-- Wide view for reading: first 6 months per cohort
SELECT cohort_month, MAX(cohort_size) AS cohort_size,
       MAX(retention_pct) FILTER (WHERE month_number = 1) AS m1,
       MAX(retention_pct) FILTER (WHERE month_number = 2) AS m2,
       MAX(retention_pct) FILTER (WHERE month_number = 3) AS m3,
       MAX(retention_pct) FILTER (WHERE month_number = 6) AS m6,
       MAX(retention_pct) FILTER (WHERE month_number = 12) AS m12
FROM q4_cohort_retention
GROUP BY cohort_month
ORDER BY cohort_month;
