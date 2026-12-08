-- =====================================================================
-- 03_quality.sql — data profiling before any analysis
-- Every number quoted in data_quality.md comes from one of these queries.
-- Run: psql -d olist -f sql/03_quality.sql
-- =====================================================================

-- 1. Order status mix, and whether timestamps agree with the status
SELECT order_status,
       COUNT(*)                              AS orders,
       COUNT(order_approved_at)              AS has_approved_at,
       COUNT(order_delivered_customer_date)  AS has_delivered_date   -- COUNT(col) skips NULLs
FROM orders
GROUP BY order_status
ORDER BY orders DESC;

-- 2. Date range and orders per month (spot partial months at both ends)
SELECT MIN(order_purchase_timestamp) AS first_purchase,
       MAX(order_purchase_timestamp) AS last_purchase
FROM orders;

-- generate_series builds every month, so a month with zero orders still
-- shows up (2016-11 has none). A plain GROUP BY would silently skip it.
WITH months AS (
    SELECT generate_series('2016-09-01'::date, '2018-10-01'::date, INTERVAL '1 month')::date AS month
)
SELECT m.month,
       COUNT(o.order_id)                                          AS orders,
       COUNT(o.order_id) FILTER (WHERE o.order_status = 'delivered') AS delivered_orders
FROM months m
LEFT JOIN orders o
       ON DATE_TRUNC('month', o.order_purchase_timestamp) = m.month
GROUP BY m.month
ORDER BY m.month;

-- 3. Status vs timestamp contradictions
SELECT 'delivered but no delivery date'      AS issue, COUNT(*) AS orders
FROM orders WHERE order_status = 'delivered' AND order_delivered_customer_date IS NULL
UNION ALL
SELECT 'not delivered but has delivery date', COUNT(*)
FROM orders WHERE order_status <> 'delivered' AND order_delivered_customer_date IS NOT NULL
UNION ALL
SELECT 'handed to carrier before approval', COUNT(*)
FROM orders WHERE order_delivered_carrier_date < order_approved_at
UNION ALL
SELECT 'delivered before purchase', COUNT(*)
FROM orders WHERE order_delivered_customer_date < order_purchase_timestamp
ORDER BY 1;   -- UNION ALL has no guaranteed order; sort so reruns are identical

-- 4. People vs customer_id (the repeat-customer trap)
SELECT COUNT(*)                           AS customer_ids,
       COUNT(DISTINCT customer_unique_id) AS unique_people
FROM customers;

-- 5. Orphans: anti-joins (NOT EXISTS) find orders missing child rows
SELECT 'orders with no items'    AS check_name, COUNT(*) AS orders
FROM orders o WHERE NOT EXISTS (SELECT 1 FROM order_items i    WHERE i.order_id = o.order_id)
UNION ALL
SELECT 'delivered orders with no items', COUNT(*)
FROM orders o WHERE o.order_status = 'delivered'
  AND NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id)
UNION ALL
SELECT 'orders with no payment', COUNT(*)
FROM orders o WHERE NOT EXISTS (SELECT 1 FROM order_payments p WHERE p.order_id = o.order_id)
UNION ALL
SELECT 'orders with no review', COUNT(*)
FROM orders o WHERE NOT EXISTS (SELECT 1 FROM order_reviews r  WHERE r.order_id = o.order_id)
ORDER BY 1;

-- 6. Duplicates in reviews
SELECT 'orders with more than one review' AS check_name, COUNT(*) AS n
FROM (SELECT order_id FROM order_reviews GROUP BY order_id HAVING COUNT(*) > 1) x
UNION ALL
SELECT 'review_ids used on more than one order', COUNT(*)
FROM (SELECT review_id FROM order_reviews GROUP BY review_id HAVING COUNT(*) > 1) x
ORDER BY 1;

-- 7. Products: missing category and untranslated categories
SELECT COUNT(*) FILTER (WHERE product_category_name IS NULL) AS products_without_category,
       COUNT(*)                                              AS products
FROM products;

SELECT DISTINCT p.product_category_name AS untranslated_category
FROM products p
LEFT JOIN category_translation t USING (product_category_name)
WHERE t.product_category_name IS NULL
  AND p.product_category_name IS NOT NULL;

-- 8. Payments: odd values
SELECT payment_type, COUNT(*) AS payments, SUM(payment_value) AS total_value
FROM order_payments GROUP BY payment_type ORDER BY payments DESC;

SELECT COUNT(*) FILTER (WHERE payment_installments = 0) AS zero_installments,
       COUNT(*) FILTER (WHERE payment_value = 0)        AS zero_value_payments
FROM order_payments;

-- 9. Do payments equal items + freight? (delivered orders)
-- Pre-aggregate BOTH sides to one row per order before joining.
-- Joining raw items to raw payments would multiply rows (fan-out).
WITH items AS (
    SELECT order_id, SUM(price + freight_value) AS items_total
    FROM order_items GROUP BY order_id
), pays AS (
    SELECT order_id, SUM(payment_value) AS paid_total
    FROM order_payments GROUP BY order_id
)
SELECT COUNT(*)                                                   AS orders_compared,
       COUNT(*) FILTER (WHERE ABS(paid_total - items_total) <= 0.01) AS exact_match,
       COUNT(*) FILTER (WHERE paid_total - items_total >  0.01)      AS paid_more,
       COUNT(*) FILTER (WHERE items_total - paid_total >  0.01)      AS paid_less,
       SUM(paid_total)  AS paid_total,
       SUM(items_total) AS items_total
FROM items
JOIN pays   USING (order_id)
JOIN orders USING (order_id)
WHERE order_status = 'delivered';

-- 10. Price / freight ranges
SELECT MIN(price) AS min_price, MAX(price) AS max_price,
       MIN(freight_value) AS min_freight, MAX(freight_value) AS max_freight,
       COUNT(*) FILTER (WHERE freight_value = 0) AS free_shipping_items
FROM order_items;

-- 11. Text consistency (city names already lower-case and trimmed?)
SELECT COUNT(*) FILTER (WHERE customer_city <> TRIM(LOWER(customer_city))) AS customer_cities_to_fix
FROM customers;
