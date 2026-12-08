-- =====================================================================
-- 91_dashboard_export.sql — data for the interactive dashboard
--
-- The dashboard filters by date, customer state and product category and
-- recalculates every number in the browser. Pre-aggregated results can't
-- be re-filtered, so this exports ORDER-LEVEL rows (one per delivered
-- order) plus one row per (order, category).
--
-- Privacy/size: the hashed Olist IDs are replaced by small integers
-- (DENSE_RANK). Output goes to build/ (git-ignored); then
-- scripts/build_dashboard_data.py packs it into docs/assets/data.js.
--
-- Run from the repo root after 04_base_views.sql and the q*.sql files:
--     psql -d olist -v ON_ERROR_STOP=1 -f sql/91_dashboard_export.sql
-- =====================================================================

DROP VIEW IF EXISTS dash_order_categories, dash_orders, dash_seller_risk;

-- One row per delivered order (same rows as order_facts: 96,478)
CREATE VIEW dash_orders AS
SELECT DENSE_RANK() OVER (ORDER BY order_id)            AS order_key,
       purchase_ts::date                                AS purchase_date,
       customer_state,
       DENSE_RANK() OVER (ORDER BY customer_unique_id)  AS customer_key,
       revenue,
       delay_days,                                      -- NULL for 8 orders
       days_to_deliver,
       review_score,                                    -- NULL if never reviewed
       COALESCE(main_payment_type, 'unknown')           AS payment_type,
       installments                                     -- NULL for the 1 order with no payment
FROM order_facts;

-- One row per (order, category). 780 orders contain 2+ categories, so
-- they appear on several rows; revenue is split exactly by item.
CREATE VIEW dash_order_categories AS
SELECT d.order_key,
       i.category,
       COUNT(*)       AS items,
       SUM(i.revenue) AS revenue
FROM item_facts i
JOIN (SELECT order_id, DENSE_RANK() OVER (ORDER BY order_id) AS order_key
      FROM order_facts) d ON d.order_id = i.order_id
GROUP BY d.order_key, i.category;

-- Inputs for the "fix at-risk sellers" what-if (Q5 segments)
CREATE VIEW dash_seller_risk AS
WITH so AS (   -- one row per (seller, order), as in q5_sellers.sql
    SELECT i.seller_id, i.order_id
    FROM item_facts i
    GROUP BY i.seller_id, i.order_id
)
SELECT s.segment,
       COUNT(DISTINCT s.seller_id)                       AS sellers,
       COUNT(*)                                          AS seller_orders,
       COUNT(f.delay_days)                               AS seller_orders_with_date,
       COUNT(*) FILTER (WHERE f.delay_days > 0)          AS late_seller_orders
FROM so
JOIN q5_seller_segments s ON s.seller_id = so.seller_id
JOIN order_facts f        ON f.order_id  = so.order_id
GROUP BY s.segment;

\copy (SELECT * FROM dash_orders ORDER BY order_key)                         TO 'build/dash_orders.csv'           WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM dash_order_categories ORDER BY order_key, category)     TO 'build/dash_order_categories.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM dash_seller_risk ORDER BY segment)                      TO 'build/dash_seller_risk.csv' WITH (FORMAT csv, HEADER true)
