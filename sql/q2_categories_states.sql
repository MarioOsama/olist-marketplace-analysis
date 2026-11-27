-- =====================================================================
-- Q2. Which product categories and customer states drive revenue?
--     Do the top categories follow a Pareto (80/20) pattern?
--
-- Scope: all delivered orders (Sep 2016 – Aug 2018), so the category and
-- state totals add up to the same total revenue as order_facts.
-- Patterns used: % of total with SUM() OVER (), cumulative share with a
-- running window, RANK, NTILE, COUNT(DISTINCT) at the right grain.
-- =====================================================================

DROP VIEW IF EXISTS q2_category_revenue, q2_pareto_summary, q2_state_revenue;

CREATE VIEW q2_category_revenue AS
WITH by_category AS (
    SELECT category,
           COUNT(DISTINCT order_id)  AS orders,   -- DISTINCT: one order can hold several items
           COUNT(*)                  AS items,
           SUM(revenue)              AS revenue
    FROM item_facts
    GROUP BY category
)
SELECT RANK() OVER (ORDER BY revenue DESC)                                 AS revenue_rank,
       category,
       orders,
       items,
       ROUND(revenue, 2)                                                   AS revenue,
       ROUND(revenue / orders, 2)                                          AS revenue_per_order,
       -- SUM(revenue) OVER () = grand total on every row -> % of total
       ROUND(100.0 * revenue / SUM(revenue) OVER (), 2)                    AS revenue_share_pct,
       -- Running total of the share, largest category first
       ROUND(100.0 * SUM(revenue) OVER (ORDER BY revenue DESC, category
                                        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
             / SUM(revenue) OVER (), 2)                                    AS cumulative_share_pct
FROM by_category
ORDER BY revenue DESC;


-- How many categories does it take to reach 80% of revenue?
CREATE VIEW q2_pareto_summary AS
SELECT COUNT(*)                                                          AS total_categories,
       ROUND(SUM(revenue_share_pct) FILTER (WHERE revenue_rank <= 10), 1)
                                                                         AS top10_share_pct,
       -- first category whose cumulative share crosses 80%
       MIN(revenue_rank) FILTER (WHERE cumulative_share_pct >= 80)       AS categories_to_reach_80pct,
       ROUND(100.0 * MIN(revenue_rank) FILTER (WHERE cumulative_share_pct >= 80)
             / COUNT(*), 1)                                              AS pct_of_categories_for_80pct
FROM q2_category_revenue;


CREATE VIEW q2_state_revenue AS
WITH by_state AS (
    SELECT customer_state,
           COUNT(*)                           AS orders,
           COUNT(DISTINCT customer_unique_id) AS customers,
           SUM(revenue)                       AS revenue,
           SUM(freight_revenue)               AS freight
    FROM order_facts
    GROUP BY customer_state
)
SELECT RANK() OVER (ORDER BY revenue DESC)                     AS revenue_rank,
       customer_state,
       orders,
       customers,
       ROUND(revenue, 2)                                       AS revenue,
       ROUND(revenue / orders, 2)                              AS aov,
       -- Freight as % of what the customer paid: remote states pay more
       ROUND(100.0 * freight / revenue, 1)                     AS freight_share_pct,
       ROUND(100.0 * revenue / SUM(revenue) OVER (), 2)        AS revenue_share_pct,
       ROUND(100.0 * SUM(revenue) OVER (ORDER BY revenue DESC
                                        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
             / SUM(revenue) OVER (), 2)                        AS cumulative_share_pct
FROM by_state
ORDER BY revenue DESC;


SELECT * FROM q2_category_revenue LIMIT 15;
SELECT * FROM q2_pareto_summary;
SELECT * FROM q2_state_revenue;
