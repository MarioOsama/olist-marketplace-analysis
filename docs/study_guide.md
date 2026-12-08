# Study guide: understand every query, then rewrite it yourself

This project goes on your CV, so an interviewer can point at any line and ask "why did you do that?".
Use this guide in three passes:

1. **Read**: for each file, read the "idea" below, then the SQL with its comments.
2. **Run and break**: change one thing (remove a `DISTINCT`, swap `RANK` for `ROW_NUMBER`) and predict the new number *before* you run it.
3. **Rewrite from memory**: do the drills at the end on a blank file, without notes. Compare with the repo only afterwards.

Saying each "explain it out loud" answer in English, and recording it, counts toward your daily speaking practice.

---

## 0. The order a query runs in (explains most errors)

`FROM/JOIN → WHERE → GROUP BY → HAVING → SELECT (incl. window functions) → ORDER BY → LIMIT`

- You can't use a `SELECT` alias in `WHERE`, because `WHERE` runs first.
- Window functions run **after** `GROUP BY`. That's why `SUM(COUNT(*)) OVER ()` works in
  `q3_delay_buckets`: the inner `COUNT(*)` is the group's count, and the outer `SUM ... OVER ()` adds up all groups.
- To filter on a window function's result (e.g. `rn = 1`), wrap it in a subquery or CTE first.

---

## 1. `01_schema.sql`: grain and keys

**Idea:** before writing any query, know the **grain** (what one row means) of every table.

| Table | One row = | Trap |
|---|---|---|
| orders | an order | – |
| customers | an order's customer record | `customer_id` ≠ person → use `customer_unique_id` |
| order_items | an item in an order | 2 units of a product = 2 rows |
| order_payments | a payment | voucher + card = 2 rows for one order |
| order_reviews | a review | some orders have 2 reviews; `review_id` isn't unique |

**Why declare keys at all?** They turn silent errors into loud ones. If a CSV had a duplicate order, the
load would fail instead of quietly doubling revenue.

**Explain it out loud:** *"Why is the primary key of order_reviews two columns?"* → because the same
review_id appears on several orders, and only the pair is unique. I found that while profiling.

---

## 2. `02_load.sql`: `\copy`

- `\copy` (psql) reads the file **on your machine**. `COPY` (SQL) reads it **on the server** and needs
  file access there. On a remote database you almost always want `\copy`.
- `FORMAT csv` understands quotes, so the review comments with line breaks load correctly. That's why
  the cleaned reviews file isn't needed.
- Load **parents before children**, or the foreign keys reject the rows.

---

## 3. `03_quality.sql`: profiling patterns

| Pattern | Where | What to remember |
|---|---|---|
| `COUNT(*)` vs `COUNT(col)` | check 1 | `COUNT(col)` skips NULLs, so one query shows how many rows have each timestamp. |
| Calendar + `LEFT JOIN` | check 2 | `generate_series` makes every month; LEFT JOIN keeps months with 0 orders (Nov 2016). `COUNT(o.order_id)` (not `COUNT(*)`) gives 0 for them. |
| **Anti-join** | check 5 | `WHERE NOT EXISTS (SELECT 1 FROM child WHERE child.id = parent.id)`, i.e. "orders with no items". Safer than `NOT IN`, which breaks if the subquery returns a NULL. |
| `GROUP BY … HAVING COUNT(*) > 1` | check 6 | The standard duplicate finder. |
| `FILTER (WHERE …)` | checks 1, 8 | PostgreSQL's conditional aggregation. Portable version: `SUM(CASE WHEN … THEN 1 ELSE 0 END)`. Know both: MySQL has no `FILTER`. |
| Pre-aggregate before joining | check 9 | See the fan-out section below. |

---

## 4. `04_base_views.sql`: the most important file

### 4a. Fan-out (row multiplication), the #1 SQL interview trap

An order with **3 items** and **2 payments**, joined raw:

```sql
SELECT o.order_id, SUM(p.payment_value)
FROM orders o
JOIN order_items i    ON i.order_id = o.order_id   -- 3 rows
JOIN order_payments p ON p.order_id = o.order_id   -- ×2 = 6 rows
GROUP BY o.order_id;                               -- payments counted 3 times!
```

**Fix:** roll each child table up to one row per order in a CTE (`items`, `pays`), then join 1-to-1.
That's exactly what `order_facts` does. Validation check 2 proves no rows were multiplied.

**Explain it out loud:** *"Your SUM doubled after a join. Why, and how do you fix it?"* → the join
multiplied rows because the other table has several rows per key. Pre-aggregate to the join key first, or
use `COUNT(DISTINCT)` for counts. (DISTINCT doesn't fix sums: two equal payments would collapse into one.)

### 4b. Deduplicate with `ROW_NUMBER`

```sql
ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY review_creation_date DESC) AS rn
... WHERE rn = 1
```
"Keep the latest row per key." Interviewers ask this constantly ("remove duplicates but keep the newest").

### 4c. Why a view for metrics?
Revenue is defined **once**. If the definition changes (e.g. exclude freight), you change one line and
every question updates. This is the same idea as measures in Power BI (Phase 3).

---

## 5. `q1_revenue_trend.sql`: time series

| Line | What it does |
|---|---|
| `LAG(revenue) OVER w` | previous month's value → MoM growth |
| `LAG(revenue, 12) OVER w` | same month last year → YoY |
| `NULLIF(x, 0)` | turns 0 into NULL, so division gives NULL instead of an error |
| `AVG(...) OVER (w ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)` | 3-month moving average |
| `SUM(...) OVER (w ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)` | running total |
| `WINDOW w AS (ORDER BY month)` | names the window once instead of repeating it |

**Gotcha:** with `ORDER BY` and no frame, the default frame is `RANGE ... CURRENT ROW`, which includes
**ties**. Writing `ROWS` explicitly avoids surprises.

**Why compare Jan–Aug with Jan–Aug?** Comparing full 2018 (8 months of data) with full 2017 (12 months) would
be unfair. Always compare like with like.

---

## 6. `q2_categories_states.sql`: share of total and Pareto

- `SUM(revenue) OVER ()`: an empty `OVER ()` means "the whole result", so each row can see the grand total.
- Cumulative share = running sum ÷ grand total, ordered by revenue descending.
- `COUNT(DISTINCT order_id)` in categories: one order can have 2 items in the same category; without
  DISTINCT you'd count it twice.
- `revenue_rank` uses `RANK()`. Know the difference:

| value | ROW_NUMBER | RANK | DENSE_RANK |
|---|---|---|---|
| 100 | 1 | 1 | 1 |
| 100 | 2 | 1 | 1 |
| 90 | 3 | 3 | 2 |

You can see a tie in `q1_peak_days` (two days with 363 orders both get rank 6, and the next is 8).

---

## 7. `q3_delivery_vs_reviews.sql`: buckets

- `CASE` creates the bucket. A second `CASE` creates `bucket_order`, so results sort logically
  (Early → 8+ late) instead of alphabetically.
- **Conditional aggregation:** `COUNT(*) FILTER (WHERE review_score <= 2) / COUNT(*)`, a % in one pass.
- `100.0 *` (not `100 *`): integer ÷ integer in PostgreSQL drops the decimals (`7/2 = 3`).
- `CORR(x, y)` = Pearson correlation. r = −0.27 looks weak, but averages by bucket show a strong
  effect. **Lesson:** most orders are early, and that mass dilutes the correlation. Look at grouped averages as
  well as one coefficient.

---

## 8. `q4_retention_cohorts.sql`: cohorts (memorize this one)

The recipe, in 4 steps:
1. **First purchase per customer:** `MIN(purchase_month) OVER (PARTITION BY customer_unique_id)`.
2. **Months since first purchase** for every purchase: `AGE()` → years×12 + months.
3. **Count distinct customers** per (cohort, month_number).
4. **Divide by the cohort size** (month 0 count).

```sql
-- skeleton to write from memory
WITH firsts AS (
  SELECT customer, month, MIN(month) OVER (PARTITION BY customer) AS cohort FROM purchases
), activity AS (
  SELECT DISTINCT customer, cohort,
         (EXTRACT(YEAR FROM AGE(month, cohort))*12 + EXTRACT(MONTH FROM AGE(month, cohort)))::int AS m
  FROM firsts
)
SELECT cohort, m, COUNT(*) AS active,
       ROUND(100.0*COUNT(*) / FIRST_VALUE(COUNT(*)) OVER (PARTITION BY cohort ORDER BY m), 2) AS pct
FROM activity GROUP BY cohort, m ORDER BY cohort, m;
```
(The repo uses `MAX(...) FILTER (WHERE month_number = 0) OVER (...)` for the cohort size. `FIRST_VALUE`
ordered by month works too. Know both.)

**Filter order matters.** If you run this skeleton on purchases already filtered to Jan 2017 – Aug 2018,
the Jan 2017 cohort has **718** people. The repo says **717**. The extra person's real first order was in
2016, so they aren't new in Jan 2017. The repo finds each customer's first month over **all** history
*first*, and only then keeps cohorts in the window. A window function sees only the rows that survive
`WHERE`, so filtering too early changes the answer.

**Why two repeat rates?** 3.0% counts 2+ orders; 2.2% counts 2+ *days*. Same-day orders are often one
basket split between sellers. Showing both is honest, and interviewers like it.

**`LEAD`** finds the next purchase date → days to second purchase → median with `PERCENTILE_CONT(0.5)`.
Median, not mean, because a few customers who return after a year would drag the mean up.

---

## 9. `q5_sellers.sql`: two-step aggregation, NTILE, PARTITION BY

- Step 1 aggregates to (seller, order); step 2 aggregates to seller. Going straight from items to seller
  would count an order with 2 items from the same seller twice in `orders` and give it double weight in
  the review average.
- `NTILE(10) OVER (ORDER BY revenue DESC)` splits sellers into 10 equal-size buckets (deciles).
- `RANK() OVER (PARTITION BY seller_state ORDER BY revenue DESC)` restarts the ranking in each state
  ("top N per group"). The classic interview version is `WHERE rank_in_state <= 3`.
- **Thresholds are set before looking at the results** (30+ orders, 15% late, 3.5★) and written in the header.
  The minimum volume stops you from flagging a seller with 2 orders and one bad review.

---

## 10. `q6_payments.sql`: medians and the "main" type

- `PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY revenue)` = median. Every AOV here is well above its median
  (R$411 vs R$237), so the distribution is **right-skewed**: a few very large orders pull the mean up.
- Installments only make sense for credit cards, so the second view filters on `main_payment_type = 'credit_card'`.

---

## 11. `99_validation.sql`: how you know the numbers are right

Three kinds of checks. Be ready to describe them in interviews, because they show you're careful:
1. **Totals reconcile:** categories, states and sellers each add up to the same grand total.
2. **Views vs raw tables:** `order_facts` revenue equals the raw `order_items` sum (no rows lost or duplicated).
3. **Orders checked by hand:** 3 tricky orders (11 items from 2 sellers, 6 payments, 2 reviews), with the
   expected values worked out manually and written in the file.

---

## 12. MySQL differences (the roadmap asks you to know them)

| PostgreSQL (this repo) | MySQL 8 |
|---|---|
| `DATE_TRUNC('month', ts)` | `DATE_FORMAT(ts, '%Y-%m-01')` |
| `date1 - date2` (days) | `DATEDIFF(date1, date2)` |
| `COUNT(*) FILTER (WHERE …)` | `SUM(CASE WHEN … THEN 1 ELSE 0 END)` |
| `generate_series` | recursive CTE |
| `PERCENTILE_CONT` | not built in (use window functions + row counts) |
| `\copy` | `LOAD DATA LOCAL INFILE` |
| `::date` cast | `CAST(x AS DATE)` |

---

## 13. Interview questions about this project (practise out loud)

1. *Walk me through this project in 2 minutes.* → Problem → data (8 tables) → the 3 traps → 3 findings with numbers → 1 recommendation.
2. *Why delivered orders only?* → see metric_dictionary.md.
3. *How do you know your numbers are right?* → section 11.
4. *Your repeat rate is 3%. Is that bad?* → for a marketplace with mostly one-off purchases (furniture, gifts), low is expected, but < 1% monthly retention means growth depends 100% on acquisition. Benchmark against similar marketplaces before calling it bad.
5. *Does late delivery cause bad reviews?* → strong, consistent pattern (dose-response: worse with each extra day), but not proven causation. Region and product type could affect both. To prove it, compare similar orders, or run an experiment on delivery estimates.
6. *What would you do with more time / data?* → margin data for profit, analysis of review text, compare sellers within the same category, test the estimate-padding idea.
7. *What was the hardest part?* → fan-out and the customer_id trap. Explain how the validation caught issues.

---

## 14. Drills: blank file, no notes, timer on

| # | Drill | Target time |
|---|---|---|
| 1 | Monthly revenue + MoM % with LAG, gap-free months with generate_series | 10 min |
| 2 | Top 3 categories per customer state by revenue (RANK + PARTITION BY) | 10 min |
| 3 | Keep the latest review per order (ROW_NUMBER) | 5 min |
| 4 | Customers with no delivered order (anti-join) | 5 min |
| 5 | 7-day moving average of daily orders | 8 min |
| 6 | Category share of total + cumulative share | 10 min |
| 7 | **Cohort retention table from scratch** (roadmap completion criterion: < 30 min) | 30 min |
| 8 | Show the fan-out bug on purpose, then fix it | 10 min |

Check each answer by comparing with the numbers in `results/`.

---

## 15. The dashboard: how it works, and how to explain it

**Why order-level data?** The `results/` tables are already aggregated, and you can't re-filter an
aggregate. A "revenue by state" table can't tell you revenue by state *for one category*. So
[`sql/91_dashboard_export.sql`](../sql/91_dashboard_export.sql) exports one row per delivered order
(plus one row per order × category), and the browser re-aggregates whatever slice you pick. It's the same
idea as Power BI: keep the facts at a fine grain, and compute measures at query time (Phase 3).

**Where the numbers come from:** [`docs/assets/metrics.js`](assets/metrics.js) holds pure functions
(`select`, `kpis`, `categories`, `delivery`…). Each one is a SQL query from this repo, rewritten as a loop.

**How you know the browser is right:** `scripts/test_dashboard_metrics.js` runs the same JS in Node and
compares 497 numbers with SQL: every Q1–Q6 result unfiltered, and 5 filter combinations computed by
[`sql/92_dashboard_checks.sql`](../sql/92_dashboard_checks.sql). Interview line: *"I didn't trust my
JavaScript, so I tested it against my SQL."*

**Design choices to be ready to defend:**
- Category filter = "orders containing that category, counting only that category's revenue". Otherwise
  a filtered category total wouldn't add up to the category's real revenue.
- Breakdowns ignore their own filter (the category chart ignores the category filter) and highlight the
  selection, so you can still compare.
- Cohorts and seller segments are **not** filtered. A seller's segment depends on their full history,
  and cohorts cut by date get hard to read. The page labels these panels "All data, not filtered".
- What-if sliders use observed averages. They size a decision; they don't forecast it. The installment card is
  framed as an A/B test because correlation isn't causation.

**Practise out loud (2 minutes):** open the dashboard, select Rio de Janeiro, and explain why its late
rate (12%) matters more than Maranhão's (17%). RJ has about 17× the orders (12,350 vs 717), so it has far more unhappy
customers in total.
