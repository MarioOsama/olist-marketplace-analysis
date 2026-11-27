-- =====================================================================
-- Q6. How do payment type and number of installments relate to order
--     value?
--
-- Grain: one row per delivered order (order_facts). An order paid with a
-- voucher + a card has 2 payment rows; order_facts already assigns its
-- "main" type (largest payment) and its max installments.
-- Installments only exist for credit cards (boleto/debit/voucher = 1), so
-- the installment analysis is restricted to credit-card orders.
-- Patterns used: CASE buckets with a sort key, PERCENTILE_CONT (median),
-- CORR, % of total.
-- =====================================================================

DROP VIEW IF EXISTS q6_payment_types, q6_installments;

CREATE VIEW q6_payment_types AS
SELECT main_payment_type                                          AS payment_type,
       COUNT(*)                                                   AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)         AS share_of_orders_pct,
       ROUND(SUM(revenue), 2)                                     AS revenue,
       ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1) AS share_of_revenue_pct,
       ROUND(AVG(revenue), 2)                                     AS aov,
       ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY revenue)::numeric, 2) AS median_order_value,
       ROUND(AVG(installments), 2)                                AS avg_installments
FROM order_facts
WHERE main_payment_type IS NOT NULL       -- 1 delivered order has no payment record
GROUP BY main_payment_type
ORDER BY orders DESC;


CREATE VIEW q6_installments AS
WITH cc AS (
    SELECT revenue,
           installments,
           CASE
               WHEN installments <= 1  THEN 1   -- 0 installments (2 rows) treated as 1
               WHEN installments <= 3  THEN 2
               WHEN installments <= 6  THEN 3
               WHEN installments <= 9  THEN 4
               ELSE 5
           END AS bucket_order,
           CASE
               WHEN installments <= 1  THEN '1 (paid in full)'
               WHEN installments <= 3  THEN '2-3'
               WHEN installments <= 6  THEN '4-6'
               WHEN installments <= 9  THEN '7-9'
               ELSE '10+'
           END AS installments_bucket
    FROM order_facts
    WHERE main_payment_type = 'credit_card'
)
SELECT bucket_order,
       installments_bucket,
       COUNT(*)                                                   AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)         AS share_of_cc_orders_pct,
       ROUND(AVG(revenue), 2)                                     AS aov,
       ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY revenue)::numeric, 2) AS median_order_value,
       ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1) AS share_of_cc_revenue_pct,
       (SELECT ROUND(CORR(installments, revenue)::numeric, 3) FROM cc) AS corr_installments_vs_value
FROM cc
GROUP BY bucket_order, installments_bucket
ORDER BY bucket_order;


SELECT * FROM q6_payment_types;
SELECT * FROM q6_installments;
