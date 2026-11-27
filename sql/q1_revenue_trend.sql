-- =====================================================================
-- Q1. How did monthly revenue, orders and AOV change over time?
--     What is the month-over-month (MoM) growth?
--
-- Scope: delivered orders, purchase months Jan 2017 – Aug 2018.
-- 2016 is excluded (a few test-like months with a gap in Nov 2016) and so
-- are Sep–Oct 2018 (the dataset ends mid-flow: 20 orders, none delivered).
-- Definitions: metric_dictionary.md
-- Patterns used: generate_series, LEFT JOIN to a calendar, LAG, moving
-- average and running total with window frames, NULLIF for safe division.
-- =====================================================================

DROP VIEW IF EXISTS q1_monthly_performance, q1_yoy_summary, q1_peak_days;

CREATE VIEW q1_monthly_performance AS
WITH calendar AS (
    -- One row per month, even if a month had no sales.
    SELECT generate_series('2017-01-01'::date, '2018-08-01'::date, INTERVAL '1 month')::date AS month
),
monthly AS (
    SELECT cal.month,
           COUNT(f.order_id)              AS orders,
           COALESCE(SUM(f.revenue), 0)    AS revenue
    FROM calendar cal
    LEFT JOIN order_facts f ON f.purchase_month = cal.month
    GROUP BY cal.month
)
SELECT month,
       orders,
       ROUND(revenue, 2)                                         AS revenue,
       ROUND(revenue / NULLIF(orders, 0), 2)                     AS aov,
       -- MoM growth: (this month - last month) / last month
       ROUND(100.0 * (revenue - LAG(revenue) OVER w)
             / NULLIF(LAG(revenue) OVER w, 0), 1)                AS revenue_mom_pct,
       ROUND(100.0 * (orders - LAG(orders) OVER w)
             / NULLIF(LAG(orders) OVER w, 0), 1)                 AS orders_mom_pct,
       -- Same month last year (only exists from Jan 2018)
       ROUND(100.0 * (revenue - LAG(revenue, 12) OVER w)
             / NULLIF(LAG(revenue, 12) OVER w, 0), 1)            AS revenue_yoy_pct,
       -- 3-month moving average smooths one-off spikes (Black Friday)
       ROUND(AVG(revenue) OVER (w ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2)
                                                                 AS revenue_3m_avg,
       ROUND(SUM(revenue) OVER (w ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW), 2)
                                                                 AS running_revenue
FROM monthly
WINDOW w AS (ORDER BY month)
ORDER BY month;


-- Like-for-like yearly comparison: Jan–Aug 2018 vs Jan–Aug 2017
CREATE VIEW q1_yoy_summary AS
SELECT EXTRACT(YEAR FROM purchase_month)::int                    AS year,
       COUNT(*)                                                  AS orders,
       ROUND(SUM(revenue), 2)                                    AS revenue,
       ROUND(SUM(revenue) / COUNT(*), 2)                         AS aov,
       COUNT(DISTINCT customer_unique_id)                        AS customers
FROM order_facts
WHERE EXTRACT(MONTH FROM purchase_month) BETWEEN 1 AND 8
  AND EXTRACT(YEAR  FROM purchase_month) IN (2017, 2018)
GROUP BY 1
ORDER BY 1;


-- The busiest single days (is the November spike one day or a season?)
CREATE VIEW q1_peak_days AS
SELECT purchase_ts::date                                         AS purchase_date,
       TO_CHAR(purchase_ts::date, 'Dy')                          AS weekday,
       COUNT(*)                                                  AS orders,
       ROUND(SUM(revenue), 2)                                    AS revenue,
       RANK() OVER (ORDER BY COUNT(*) DESC)                      AS day_rank
FROM order_facts
GROUP BY purchase_ts::date
ORDER BY orders DESC
LIMIT 10;


SELECT * FROM q1_monthly_performance;
SELECT * FROM q1_yoy_summary;
SELECT * FROM q1_peak_days;
