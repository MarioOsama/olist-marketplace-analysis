-- =====================================================================
-- Q5. Which sellers are top performers, and which are at risk
--     (late deliveries, low ratings)?
--
-- Grain: one row per seller. Delivery and review data live at ORDER level,
-- so a seller is judged on the orders they shipped. In the 1,278 orders
-- that mix several sellers, every seller in the order gets that order's
-- delay and review (a known limitation, written down in the README).
--
-- Segments (thresholds are business choices, set before looking at who
-- lands in them; minimum volume avoids judging a seller on 3 orders):
--   Top performer : top 10% by revenue (NTILE), avg review >= 4.2,
--                   late rate <= 5%
--   At risk       : 30+ orders AND (late rate >= 15% OR avg review < 3.5)
-- Patterns used: two-step aggregation (seller-order, then seller), NTILE,
-- RANK within PARTITION BY state, CASE segmentation.
-- =====================================================================

DROP VIEW IF EXISTS q5_seller_scorecard, q5_seller_segments, q5_seller_concentration;

CREATE VIEW q5_seller_scorecard AS
WITH seller_orders AS (
    -- Step 1: one row per (seller, order). Avoids counting an order twice
    -- when a seller shipped 2+ items in it.
    SELECT i.seller_id,
           i.seller_state,
           i.order_id,
           SUM(i.revenue) AS revenue
    FROM item_facts i
    GROUP BY i.seller_id, i.seller_state, i.order_id
),
per_seller AS (
    -- Step 2: one row per seller
    SELECT so.seller_id,
           so.seller_state,
           COUNT(*)                                                     AS orders,
           SUM(so.revenue)                                              AS revenue,
           COUNT(f.delay_days)                                          AS orders_with_delivery_date,
           COUNT(*) FILTER (WHERE f.delay_days > 0)                     AS late_orders,
           COUNT(f.review_score)                                        AS reviewed_orders,
           AVG(f.review_score)                                          AS avg_review
    FROM seller_orders so
    JOIN order_facts f ON f.order_id = so.order_id
    GROUP BY so.seller_id, so.seller_state
)
SELECT seller_id,
       seller_state,
       orders,
       ROUND(revenue, 2)                                                AS revenue,
       ROUND(100.0 * late_orders / NULLIF(orders_with_delivery_date, 0), 1) AS late_rate_pct,
       ROUND(avg_review, 2)                                             AS avg_review,
       reviewed_orders,
       RANK()  OVER (ORDER BY revenue DESC)                             AS revenue_rank,
       RANK()  OVER (PARTITION BY seller_state ORDER BY revenue DESC)   AS rank_in_state,
       NTILE(10) OVER (ORDER BY revenue DESC)                           AS revenue_decile   -- 1 = top 10%
FROM per_seller;


CREATE VIEW q5_seller_segments AS
SELECT *,
       CASE
           WHEN orders >= 30 AND (late_rate_pct >= 15 OR avg_review < 3.5) THEN 'At risk'
           WHEN revenue_decile = 1 AND avg_review >= 4.2 AND late_rate_pct <= 5 THEN 'Top performer'
           ELSE 'Other'
       END AS segment
FROM q5_seller_scorecard;


-- How concentrated is revenue across sellers?
CREATE VIEW q5_seller_concentration AS
SELECT revenue_decile,
       COUNT(*)                                                    AS sellers,
       SUM(orders)                                                 AS seller_orders,
       ROUND(SUM(revenue), 2)                                      AS revenue,
       ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1)  AS revenue_share_pct
FROM q5_seller_scorecard
GROUP BY revenue_decile
ORDER BY revenue_decile;


SELECT segment,
       COUNT(*)                                          AS sellers,
       ROUND(SUM(revenue), 2)                            AS revenue,
       ROUND(100.0 * SUM(revenue) / (SELECT SUM(revenue) FROM q5_seller_scorecard), 1) AS revenue_share_pct,
       ROUND(AVG(late_rate_pct), 1)                      AS avg_late_rate_pct,
       ROUND(AVG(avg_review), 2)                         AS avg_review
FROM q5_seller_segments
GROUP BY segment
ORDER BY revenue DESC;

SELECT * FROM q5_seller_concentration;

-- The 10 biggest at-risk sellers (largest revenue exposed)
SELECT seller_id, seller_state, orders, revenue, late_rate_pct, avg_review, revenue_rank
FROM q5_seller_segments
WHERE segment = 'At risk'
ORDER BY revenue DESC
LIMIT 10;

-- Top seller in each of the 5 largest seller states
SELECT seller_state, seller_id, orders, revenue, late_rate_pct, avg_review
FROM q5_seller_scorecard
WHERE rank_in_state = 1
  AND seller_state IN (SELECT seller_state FROM q5_seller_scorecard
                       GROUP BY seller_state ORDER BY SUM(revenue) DESC LIMIT 5)
ORDER BY revenue DESC;
