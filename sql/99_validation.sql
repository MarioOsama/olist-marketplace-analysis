-- =====================================================================
-- 99_validation.sql — do the numbers agree with each other?
-- Run after all q*.sql files. Every row should say PASS.
-- =====================================================================

-- ---------- Part A: reconciliation checks --------------------------------
WITH total AS (SELECT SUM(revenue) AS rev, COUNT(*) AS orders FROM order_facts),
checks AS (
    -- 1. Item-level view and order-level view give the same revenue
    SELECT 1 AS n, 'item_facts revenue = order_facts revenue' AS check_name,
           (SELECT rev FROM total) AS expected,
           (SELECT SUM(revenue) FROM item_facts) AS actual
    UNION ALL
    -- 2. Base views vs the raw tables (no rows lost or duplicated by joins)
    SELECT 2, 'order_facts revenue = raw order_items of delivered orders',
           (SELECT SUM(oi.price + oi.freight_value) FROM order_items oi
              JOIN orders o USING (order_id) WHERE o.order_status = 'delivered'),
           (SELECT rev FROM total)
    UNION ALL
    SELECT 3, 'order_facts has one row per delivered order',
           (SELECT COUNT(*) FROM orders WHERE order_status = 'delivered'),
           (SELECT COUNT(DISTINCT order_id) FROM order_facts)
    UNION ALL
    -- 3. Q2 categories and states each add up to the total
    SELECT 4, 'Q2 category revenue sums to total',
           (SELECT ROUND(rev, 2) FROM total), (SELECT SUM(revenue) FROM q2_category_revenue)
    UNION ALL
    SELECT 5, 'Q2 state revenue sums to total',
           (SELECT ROUND(rev, 2) FROM total), (SELECT SUM(revenue) FROM q2_state_revenue)
    UNION ALL
    SELECT 6, 'Q2 category shares sum to 100%',
           100, (SELECT ROUND(SUM(revenue_share_pct), 0) FROM q2_category_revenue)
    UNION ALL
    -- 4. Q1 running total ends at the sum of its months, and equals the
    --    total for the same window computed independently
    SELECT 7, 'Q1 running revenue (Aug 2018) = window total',
           (SELECT ROUND(SUM(revenue), 2) FROM order_facts
              WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'),
           (SELECT running_revenue FROM q1_monthly_performance WHERE month = '2018-08-01')
    UNION ALL
    SELECT 8, 'Q1 monthly orders sum = window order count',
           (SELECT COUNT(*) FROM order_facts
              WHERE purchase_month BETWEEN '2017-01-01' AND '2018-08-01'),
           (SELECT SUM(orders) FROM q1_monthly_performance)
    UNION ALL
    -- 5. Q3 buckets cover every order with a delay and a review
    SELECT 9, 'Q3 delay buckets cover all reviewed+dated orders',
           (SELECT COUNT(*) FROM order_facts WHERE delay_days IS NOT NULL AND review_score IS NOT NULL),
           (SELECT SUM(orders) FROM q3_delay_buckets)
    UNION ALL
    -- 6. Q4 cohort sizes = people whose first order falls in the window
    SELECT 10, 'Q4 cohort sizes sum = first-time customers Jan17-Aug18',
           (SELECT COUNT(*) FROM (SELECT customer_unique_id, MIN(purchase_month) AS m
                                  FROM order_facts GROUP BY 1) x
             WHERE m BETWEEN '2017-01-01' AND '2018-08-01'),
           (SELECT SUM(active_customers) FROM q4_cohort_retention WHERE month_number = 0)
    UNION ALL
    SELECT 11, 'Q4 customers = distinct customer_unique_id in order_facts',
           (SELECT COUNT(DISTINCT customer_unique_id) FROM order_facts),
           (SELECT customers FROM q4_repeat_summary)
    UNION ALL
    -- 7. Q5 seller revenue sums to the total
    SELECT 12, 'Q5 seller revenue sums to total',
           (SELECT ROUND(rev, 2) FROM total), (SELECT SUM(revenue) FROM q5_seller_scorecard)
    UNION ALL
    -- 8. Q6 payment types cover every order that has a payment
    SELECT 13, 'Q6 payment-type orders = delivered orders with a payment',
           (SELECT COUNT(*) FROM order_facts WHERE paid_total IS NOT NULL),
           (SELECT SUM(orders) FROM q6_payment_types)
)
SELECT n, check_name, expected, actual,
       CASE WHEN ABS(expected - actual) <= 0.05 THEN 'PASS' ELSE 'FAIL' END AS status
FROM checks
ORDER BY n;


-- ---------- Part B: spot-check 3 tricky orders by hand -------------------
-- Compare the raw rows with what order_facts says. The expected values
-- were worked out by hand from the raw rows and are written next to them.

-- (1) 11 items from more than one seller.
--     Expect: items_count = 11, revenue = sum of the 11 (price + freight) = 853.94
SELECT order_item_id, seller_id, price, freight_value
FROM order_items WHERE order_id = '5a3b1c29a49756e75f1ef513383c0c12' ORDER BY order_item_id;
SELECT order_id, items_count, revenue
FROM order_facts WHERE order_id = '5a3b1c29a49756e75f1ef513383c0c12';

-- (2) Paid with 1 credit card + 5 vouchers.
--     Expect: main_payment_type = voucher (the 8.75 voucher is the largest single
--     payment), paid_total = 32.00, one row in order_facts (not 6).
SELECT payment_sequential, payment_type, payment_installments, payment_value
FROM order_payments WHERE order_id = '009ac365164f8e06f59d18a08045f6c4' ORDER BY payment_sequential;
SELECT order_id, paid_total, main_payment_type, installments, revenue
FROM order_facts WHERE order_id = '009ac365164f8e06f59d18a08045f6c4';

-- (3) Reviewed twice: 3 stars on 2018-03-21, then 1 star on 2018-03-29.
--     Expect: review_score = 1 (the latest review wins).
SELECT review_id, review_score, review_creation_date
FROM order_reviews WHERE order_id = '02355020fd0a40a0d56df9f6ff060413' ORDER BY review_creation_date;
SELECT order_id, review_score
FROM order_facts WHERE order_id = '02355020fd0a40a0d56df9f6ff060413';
