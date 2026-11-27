-- =====================================================================
-- 04_base_views.sql — the metric definitions, written once
--
-- Every business query reads from these two views, so "revenue" or
-- "review score" can't mean different things in different files.
-- See metric_dictionary.md for the plain-English definitions.
--
--   order_facts  one row per DELIVERED order
--   item_facts   one row per item of a DELIVERED order
-- =====================================================================

DROP VIEW IF EXISTS item_facts, order_facts;

CREATE VIEW order_facts AS
WITH
-- 1) Items rolled up to ONE row per order before joining anything.
--    This is the fan-out guard: joining raw items to raw payments would
--    repeat each payment once per item and inflate the totals.
items AS (
    SELECT order_id,
           COUNT(*)                   AS items_count,
           SUM(price)                 AS product_revenue,
           SUM(freight_value)         AS freight_revenue,
           SUM(price + freight_value) AS revenue
    FROM order_items
    GROUP BY order_id
),
-- 2) Payments rolled up to one row per order. The "main" payment type
--    is the one that paid the largest share of the order.
pay_ranked AS (
    SELECT order_id, payment_type, payment_installments, payment_value,
           ROW_NUMBER() OVER (PARTITION BY order_id
                              ORDER BY payment_value DESC, payment_sequential) AS rn
    FROM order_payments
),
pays AS (
    SELECT order_id,
           SUM(payment_value)                       AS paid_total,
           MAX(payment_type) FILTER (WHERE rn = 1)  AS main_payment_type,
           MAX(payment_installments)                AS installments
    FROM pay_ranked
    GROUP BY order_id
),
-- 3) One review per order: 547 orders have several reviews; keep the
--    most recent one (classic de-duplication with ROW_NUMBER).
review_latest AS (
    SELECT order_id, review_score
    FROM (
        SELECT order_id, review_score,
               ROW_NUMBER() OVER (PARTITION BY order_id
                                  ORDER BY review_creation_date DESC,
                                           review_answer_timestamp DESC) AS rn
        FROM order_reviews
    ) r
    WHERE rn = 1
)
SELECT o.order_id,
       c.customer_unique_id,
       c.customer_state,
       o.order_purchase_timestamp                               AS purchase_ts,
       DATE_TRUNC('month', o.order_purchase_timestamp)::date    AS purchase_month,
       i.items_count,
       i.product_revenue,
       i.freight_revenue,
       i.revenue,
       p.paid_total,
       p.main_payment_type,
       p.installments,
       o.order_delivered_customer_date                          AS delivered_ts,
       o.order_estimated_delivery_date                          AS estimated_ts,
       -- Positive = late, negative = early, 0 = on the promised day.
       -- NULL for the 8 delivered orders with no delivery date.
       (o.order_delivered_customer_date::date
        - o.order_estimated_delivery_date::date)                AS delay_days,
       (o.order_delivered_customer_date::date
        - o.order_purchase_timestamp::date)                     AS days_to_deliver,
       rv.review_score
FROM orders o
JOIN customers c        ON c.customer_id = o.customer_id
JOIN items i            ON i.order_id    = o.order_id        -- every delivered order has items
LEFT JOIN pays p        ON p.order_id    = o.order_id        -- 1 delivered order has no payment row
LEFT JOIN review_latest rv ON rv.order_id = o.order_id       -- some orders were never reviewed
WHERE o.order_status = 'delivered';


CREATE VIEW item_facts AS
SELECT oi.order_id,
       oi.order_item_id,
       oi.product_id,
       oi.seller_id,
       s.seller_state,
       c.customer_unique_id,
       c.customer_state,
       DATE_TRUNC('month', o.order_purchase_timestamp)::date AS purchase_month,
       -- English name; fall back to the Portuguese name for the 2
       -- untranslated categories, and 'unknown' for products with none.
       COALESCE(t.product_category_name_english,
                p.product_category_name,
                'unknown')                                    AS category,
       oi.price,
       oi.freight_value,
       oi.price + oi.freight_value                            AS revenue
FROM order_items oi
JOIN orders o     ON o.order_id    = oi.order_id
JOIN customers c  ON c.customer_id = o.customer_id
JOIN sellers s    ON s.seller_id   = oi.seller_id
JOIN products p   ON p.product_id  = oi.product_id
LEFT JOIN category_translation t
                  ON t.product_category_name = p.product_category_name
WHERE o.order_status = 'delivered';
