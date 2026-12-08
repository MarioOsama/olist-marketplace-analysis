-- =====================================================================
-- 92_dashboard_checks.sql — expected numbers for the dashboard test
--
-- The dashboard recalculates metrics in JavaScript. This file computes the
-- same metrics in SQL for a few filter combinations, and
-- scripts/test_dashboard_metrics.js checks that both agree.
-- Output: build/dash_checks.csv (scenario, metric, value)
-- =====================================================================

DROP VIEW IF EXISTS dash_checks;

CREATE VIEW dash_checks AS
WITH scenarios (scenario, from_month, to_month, state, category) AS (
    VALUES ('all',                     '2016-09-01'::date, '2018-08-01'::date, NULL,  NULL),
           ('state=RJ',                '2016-09-01',       '2018-08-01',       'RJ',  NULL),
           ('category=health_beauty',  '2016-09-01',       '2018-08-01',       NULL,  'health_beauty'),
           ('2018 Jan-Aug; state=SP',  '2018-01-01',       '2018-08-01',       'SP',  NULL),
           ('state=MG; category=watches_gifts; 2017',
                                       '2017-01-01',       '2017-12-01',       'MG',  'watches_gifts')
),
-- Orders in scope per scenario, with the revenue that counts:
-- the whole order, or only the chosen category's items.
scoped AS (
    SELECT s.scenario, f.order_id, f.customer_unique_id, f.delay_days, f.review_score,
           CASE WHEN s.category IS NULL THEN f.revenue
                ELSE (SELECT SUM(i.revenue) FROM item_facts i
                      WHERE i.order_id = f.order_id AND i.category = s.category)
           END AS revenue
    FROM scenarios s
    JOIN order_facts f
      ON f.purchase_month BETWEEN s.from_month AND s.to_month
     AND (s.state IS NULL OR f.customer_state = s.state)
     AND (s.category IS NULL OR EXISTS (SELECT 1 FROM item_facts i
                                        WHERE i.order_id = f.order_id AND i.category = s.category))
),
per_customer AS (
    SELECT scenario, customer_unique_id, COUNT(*) AS orders
    FROM scoped GROUP BY scenario, customer_unique_id
),
metrics AS (
    SELECT sc.scenario,
           ROUND(SUM(revenue), 2)                                                     AS revenue,
           COUNT(*)                                                                   AS orders,
           ROUND(100.0 * COUNT(*) FILTER (WHERE delay_days > 0)
                 / NULLIF(COUNT(delay_days), 0), 4)                                   AS late_rate,
           ROUND(AVG(review_score), 4)                                                AS avg_review
    FROM scoped sc GROUP BY sc.scenario
),
cust AS (
    SELECT scenario, COUNT(*) AS customers,
           ROUND(100.0 * COUNT(*) FILTER (WHERE orders >= 2) / COUNT(*), 4) AS repeat_rate
    FROM per_customer GROUP BY scenario
)
SELECT m.scenario, x.metric, x.value
FROM metrics m
JOIN cust c USING (scenario)
CROSS JOIN LATERAL (VALUES ('revenue', m.revenue), ('orders', m.orders::numeric),
                           ('customers', c.customers::numeric), ('repeat_rate', c.repeat_rate),
                           ('late_rate', m.late_rate), ('avg_review', m.avg_review)) AS x(metric, value);

\copy (SELECT * FROM dash_checks ORDER BY scenario, metric) TO 'build/dash_checks.csv' WITH (FORMAT csv, HEADER true)
