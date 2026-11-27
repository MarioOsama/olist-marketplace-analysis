# Metric dictionary

These definitions were written **before** the analysis queries. They are implemented once, in
[`sql/04_base_views.sql`](sql/04_base_views.sql), and every business query reads from those views, so a
metric can't quietly mean different things in different files.

## Scope decisions

| Decision | Choice | Why |
|---|---|---|
| Which orders count? | **Delivered orders only** (`order_status = 'delivered'`, 96,478 of 99,441) | Canceled/unavailable orders never became revenue, and shipped/invoiced/processing orders were still in flight when the data was extracted. |
| Which date? | **Purchase date** (`order_purchase_timestamp`) | It's when the customer decided to buy, so it's the date demand happened. |
| Trend window | **Jan 2017 – Aug 2018** for monthly trends and cohorts | 2016 has 3 sparse months and no orders at all in Nov 2016; Sep–Oct 2018 have 20 orders and none delivered. Partial months would show fake crashes/spikes. |
| Who is a customer? | **`customer_unique_id`** | `customer_id` is re-issued on every order, so it can't identify a returning person. |

## Metrics

| Metric | Definition | SQL |
|---|---|---|
| **Revenue** | What customers paid for items **plus freight**, for delivered orders. Payment interest is excluded. | `SUM(price + freight_value)` |
| Product revenue | Item prices only, no freight | `SUM(price)` |
| **Orders** | Count of delivered orders | `COUNT(*)` on `order_facts` |
| **AOV** (average order value) | Revenue ÷ orders | `SUM(revenue) / COUNT(*)` |
| **MoM growth %** | (this month − previous month) ÷ previous month | `LAG()` over months |
| **YoY growth %** | Same month 12 months earlier; headline uses Jan–Aug 2018 vs Jan–Aug 2017 (like for like) | `LAG(x, 12)` |
| **% of total** | Group revenue ÷ total revenue | `SUM(x) OVER ()` |
| **Delivery delay (days)** | Delivered date − estimated date (calendar days). > 0 late, 0 on the estimated day, < 0 early | `delivered::date - estimated::date` |
| **Late order** | Delivery delay > 0 days | |
| **Late rate %** | Late orders ÷ delivered orders that have a delivery date | `COUNT(*) FILTER (WHERE delay_days > 0)` |
| **Review score** | 1–5 stars. If an order was reviewed more than once, the **most recent** review counts | `ROW_NUMBER()` per order |
| **Repeat rate %** | Customers with 2+ delivered orders ÷ all customers. Also reported with "2+ different purchase days" (same-day orders are usually one basket split between sellers) | |
| **Cohort** | The month of a customer's **first** delivered order | `MIN(purchase_month) OVER (PARTITION BY customer)` |
| **Retention % (month N)** | Share of a cohort that placed another delivered order N months after the cohort month | |
| **Main payment type** | For orders paid in several parts, the type of the largest single payment | `ROW_NUMBER()` per order by value |
| **Installments** | Highest number of installments among the order's payments (credit cards only; other types are 1) | `MAX(payment_installments)` |
| **Seller late rate / avg review** | Computed over the orders a seller shipped. In orders with several sellers, every seller gets that order's delay and review | |

## Revenue check against payments

For delivered orders, payments total **R$15,422,462** vs. items + freight **R$15,419,630** (orders that have
both). 96,178 of 96,477 orders match to the cent; the small gap is mostly installment interest. Revenue
here uses the item side, because it can be split by product, category and seller and payments can't.
