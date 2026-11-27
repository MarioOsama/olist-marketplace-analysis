-- =====================================================================
-- Q3. How does delivery delay (actual vs estimated date) relate to the
--     review score?
--
-- Scope: delivered orders that have both a delivery date and a review
-- (95,824 orders). delay_days = delivered date - estimated date.
-- Patterns used: CASE bucketing, conditional aggregation
-- (COUNT(*) FILTER / AVG(CASE ...)), CORR, a sort-key column so buckets
-- appear in logical order rather than alphabetical order.
-- =====================================================================

DROP VIEW IF EXISTS q3_delay_buckets, q3_late_vs_ontime, q3_late_rate_by_month, q3_late_rate_by_state;

CREATE VIEW q3_delay_buckets AS
WITH bucketed AS (
    SELECT order_id,
           review_score,
           delay_days,
           CASE
               WHEN delay_days <= -1 THEN 1
               WHEN delay_days  =  0 THEN 2
               WHEN delay_days <=  3 THEN 3
               WHEN delay_days <=  7 THEN 4
               ELSE 5
           END AS bucket_order,
           CASE
               WHEN delay_days <= -1 THEN 'Early'
               WHEN delay_days  =  0 THEN 'On the estimated day'
               WHEN delay_days <=  3 THEN '1-3 days late'
               WHEN delay_days <=  7 THEN '4-7 days late'
               ELSE '8+ days late'
           END AS delay_bucket
    FROM order_facts
    WHERE delay_days IS NOT NULL
      AND review_score IS NOT NULL
)
SELECT bucket_order,
       delay_bucket,
       COUNT(*)                                                         AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)               AS share_of_orders_pct,
       ROUND(AVG(review_score), 2)                                      AS avg_review_score,
       ROUND(100.0 * COUNT(*) FILTER (WHERE review_score <= 2) / COUNT(*), 1) AS pct_1_2_stars,
       ROUND(100.0 * COUNT(*) FILTER (WHERE review_score  = 5) / COUNT(*), 1) AS pct_5_stars
FROM bucketed
GROUP BY bucket_order, delay_bucket
ORDER BY bucket_order;


-- Headline comparison: late (1+ days) vs not late.
-- corr_delay_vs_score is the Pearson correlation over all these orders
-- (a scalar subquery, so the same value appears on both rows).
CREATE VIEW q3_late_vs_ontime AS
WITH base AS (
    SELECT CASE WHEN delay_days > 0 THEN 'Late' ELSE 'On time or early' END AS delivery,
           delay_days, review_score, days_to_deliver
    FROM order_facts
    WHERE delay_days IS NOT NULL AND review_score IS NOT NULL
)
SELECT delivery,
       COUNT(*)                                                         AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)               AS share_of_orders_pct,
       ROUND(AVG(review_score), 2)                                      AS avg_review_score,
       ROUND(100.0 * COUNT(*) FILTER (WHERE review_score <= 2) / COUNT(*), 1) AS pct_1_2_stars,
       ROUND(AVG(days_to_deliver), 1)                                   AS avg_days_to_deliver,
       (SELECT ROUND(CORR(delay_days, review_score)::numeric, 3) FROM base)
                                                                        AS corr_delay_vs_score
FROM base
GROUP BY delivery
ORDER BY delivery;


-- Is lateness getting better or worse? (Black Friday stress shows here)
CREATE VIEW q3_late_rate_by_month AS
SELECT purchase_month,
       COUNT(*)                                                          AS delivered_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE delay_days > 0) / COUNT(*), 1) AS late_rate_pct,
       ROUND(AVG(days_to_deliver), 1)                                    AS avg_days_to_deliver
FROM order_facts
WHERE delay_days IS NOT NULL
  AND purchase_month BETWEEN '2017-01-01' AND '2018-08-01'
GROUP BY purchase_month
ORDER BY purchase_month;


-- Where is lateness worst? (states with at least 500 delivered orders)
CREATE VIEW q3_late_rate_by_state AS
SELECT customer_state,
       COUNT(*)                                                          AS delivered_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE delay_days > 0) / COUNT(*), 1) AS late_rate_pct,
       ROUND(AVG(days_to_deliver), 1)                                    AS avg_days_to_deliver,
       ROUND(AVG(review_score), 2)                                       AS avg_review_score
FROM order_facts
WHERE delay_days IS NOT NULL
GROUP BY customer_state
HAVING COUNT(*) >= 500
ORDER BY late_rate_pct DESC;


SELECT * FROM q3_delay_buckets;
SELECT * FROM q3_late_vs_ontime;
SELECT * FROM q3_late_rate_by_month;
SELECT * FROM q3_late_rate_by_state;
