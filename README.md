# Olist Marketplace: Performance & Customer Retention Analysis (SQL)

**Multi-table PostgreSQL analysis of ~100k real e-commerce orders from Olist, a Brazilian marketplace (Sep 2016 – Aug 2018).**

`PostgreSQL 16` · `CTEs` · `window functions` · `cohort analysis` · `data validation` · `Python (matplotlib) for charts` · `interactive dashboard (JavaScript)`

### ▶ [Open the interactive dashboard](https://marioosama.github.io/olist-marketplace-analysis/)

Filter by period, customer state and product category, and every KPI, chart and finding recalculates. The **Decisions** tab turns the recommendations into cards with evidence, owners and **what-if sliders** (e.g. "if the late rate drops to 3%, how many fewer 1–2★ reviews?").

[![Dashboard overview](reports/charts/dashboard_overview.png)](https://marioosama.github.io/olist-marketplace-analysis/)

## Key findings

1. **Late deliveries hurt ratings badly.** Orders that arrived after the estimated date average **2.27★ vs 4.29★** for on-time orders, and **62% of late orders get 1–2 stars** (vs 9%). 6.8% of orders are late, rising to **12% in the North/Northeast** and **19% of March 2018 orders**.
2. **Growth comes only from new customers.** Revenue grew **2.4× year over year** (Jan–Aug 2018 vs 2017) while AOV stayed flat (~R$160). Only **3.0% of customers ever buy twice**, and fewer than 1% come back in any later month. Since January 2018, revenue has been flat at about R$1.0–1.1M a month.
3. **Revenue is concentrated.** São Paulo state brings in **37%** of revenue, and SP+RJ+MG bring in 63%. **18 of 74 categories make 80% of revenue**, and the **top 10% of sellers make 66%**.

![Monthly revenue](reports/charts/q1_monthly_revenue.png)

## Business problem

Olist's Head of Marketplace is preparing for the leadership meeting and wants to know **what drove growth, where revenue is concentrated, and why so few customers come back**. Six questions:

| # | Question | Query |
|---|---|---|
| Q1 | How did monthly revenue, orders and AOV change? What is MoM growth? | [`q1_revenue_trend.sql`](sql/q1_revenue_trend.sql) |
| Q2 | Which categories and states drive revenue? Is there a Pareto (80/20) pattern? | [`q2_categories_states.sql`](sql/q2_categories_states.sql) |
| Q3 | How does delivery delay relate to review score? | [`q3_delivery_vs_reviews.sql`](sql/q3_delivery_vs_reviews.sql) |
| Q4 | What share of customers return? What does cohort retention look like? | [`q4_retention_cohorts.sql`](sql/q4_retention_cohorts.sql) |
| Q5 | Which sellers are top performers, and which are at risk? | [`q5_sellers.sql`](sql/q5_sellers.sql) |
| Q6 | How do payment type and installments relate to order value? | [`q6_payments.sql`](sql/q6_payments.sql) |

A one-page version for non-technical readers: **[findings memo](reports/findings_memo.md)**.

## Data

[Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (Kaggle, CC BY-NC-SA 4.0): 8 related tables, 99,441 orders. The raw CSVs are **not** in this repo; download them from Kaggle into `csv_data/`.

```
customers ──< orders ──< order_items >── products ── category_translation
                 │             └───────> sellers
                 ├──< order_payments
                 └──< order_reviews
```

Before any analysis I profiled every table ([data_quality.md](data_quality.md)) and wrote down every metric definition ([metric_dictionary.md](metric_dictionary.md)). The issues that change the answers:

- `customer_id` is **per order**. Counting it as a person gives a 0% repeat rate, so repeat customers use `customer_unique_id` (96,096 people).
- 547 orders were reviewed twice; only the latest review counts.
- Orders can have several payments and several items, so both are rolled up to one row per order **before** joining. This avoids the fan-out that inflates totals.
- Scope: delivered orders; monthly trends use Jan 2017 – Aug 2018 because the months before and after are incomplete.

## Approach

```
CSV ──\copy──> PostgreSQL (PKs + FKs) ──> 03 quality profiling
                                     └──> 04 base views (order_facts, item_facts: metrics defined once)
                                            └──> Q1–Q6 queries (one view per result)
                                                   ├──> 99 validation (13 reconciliation checks + 3 orders checked by hand)
                                                   ├──> results/*.csv ──> charts (matplotlib)
                                                   └──> 91 order-level export ──> docs/assets/data.js ──> dashboard
                                                          (92 + a Node test check the dashboard's JavaScript against SQL: 497 numbers)
```

SQL techniques used: CTEs, `LAG`/`LEAD`, running totals and moving averages with window frames, `RANK`/`NTILE`/`ROW_NUMBER`, `PARTITION BY`, `SUM() OVER ()` for % of total, `generate_series` for gap-free months, conditional aggregation with `FILTER`, anti-joins with `NOT EXISTS`, `PERCENTILE_CONT`, `CORR`, `NULLIF` for safe division.

## Findings

### Q1 — Revenue trend
- **R$15.42M** revenue from **96,478** delivered orders; AOV **R$159.83**.
- Jan–Aug 2018 vs Jan–Aug 2017: orders **+140%**, revenue **+143%**, but AOV only R$157.87 → R$160.12. **Growth came from more orders, not bigger baskets.**
- 2017 grew about 24% a month on average. In 2018 revenue **stopped growing**: every month from Jan to Aug was between R$0.97M and R$1.13M.
- Black Friday (**24 Nov 2017**) had **1,147 orders**, about 6× a typical November day (median 183). November 2017 is the biggest month (R$1.15M, +54% MoM).

**So what:** the acquisition engine that drove 2017 has flattened out, and retention (Q4) isn't making up the difference.

### Q2 — Categories and states
![Category Pareto](reports/charts/q2_category_pareto.png)
- Pareto holds: **18 of 74 categories (24%) = 80% of revenue**; top 10 = 62%. Leaders: health & beauty (9.2%), watches & gifts (8.2%), bed/bath/table (7.9%).
- **SP = 37.4%** of revenue; 7 states (SP, RJ, MG, RS, PR, SC, BA) = 81%.
- Customers in remote states pay more per order (AOV R$190–267 in North/Northeast states vs R$142 in SP), and freight is a bigger part of it (up to 22% in RR vs 12% in SP).

**So what:** marketing and logistics improvements in the Southeast and in a few categories cover most of the business. Remote states buy bigger baskets but pay heavy freight.

### Q3 — Delivery delay vs. reviews
![Delay vs review](reports/charts/q3_delay_vs_review.png)
- Reviews fall steadily as delays grow: early 4.29★ → on the day 4.03★ → 1–3 days late 3.29★ → 4–7 days 2.10★ → 8+ days 1.70★.
- Correlation between delay days and score: **r = −0.27** across all orders (most orders arrive early, which hides the effect; inside the late buckets it's very strong).
- Late rate spiked after peaks: **12.4%** for Nov 2017 orders, then **14.1% (Feb)** and **19.0% (Mar 2018)**.
- Worst states (500+ orders): MA 17.4%, CE 13.8%, BA 12.2%, **RJ 12.1%** (a big market) vs SP 4.5%.

**So what:** late delivery is the clearest driver of bad reviews in the data, and it is something operations can fix.

### Q4 — Repeat purchases and cohort retention
![Cohort retention](reports/charts/q4_cohort_retention.png)
- **93,358** customers; **3.0%** have 2+ orders (2.2% on different days). Repeat customers produce **5.6%** of revenue.
- Retention is under 1% in every cohort and month: on average **0.48%** buy again in month 1, falling to about 0.2% by month 6–12.
- Median time between first and second purchase: **74 days**.

**So what:** Olist is almost entirely a one-time-purchase marketplace. Even small retention gains add revenue without new acquisition cost.

### Q5 — Sellers
- **2,970** sellers with delivered orders; the **top 10% (297) make 66.3%** of revenue.
- **75 top performers** (top 10% revenue, ≥4.2★, ≤5% late) = 12.8% of revenue.
- **47 at-risk sellers** (30+ orders and ≥15% late or <3.5★) = **R$565k (3.7%)**, avg late rate 17.1%, avg 3.60★. Full list: [`results/q5_seller_scorecard.csv`](results/q5_seller_scorecard.csv).

### Q6 — Payments and installments
![Installments](reports/charts/q6_installments_vs_value.png)
- Credit card: **75.5%** of orders, 78.5% of revenue, AOV R$166. Boleto (bank slip): 19.9%, AOV R$144.
- **68%** of card orders use 2+ installments. AOV climbs from **R$101** (paid in full) to **R$411** (10+ installments); r = 0.37.

**So what:** installments go with big baskets (this is correlation, not proof that installments *cause* bigger baskets). Interest-free installments are worth keeping for high-ticket categories.

## Recommendations

1. **Make the delivery promise reliable, starting with peak season and the North/Northeast + RJ.** Plan carrier capacity before Black Friday, and set more realistic estimates where the late rate is above 10%. *Rough size: cutting the late rate from 6.8% to 3% means ~3,600 fewer late orders, which at the observed gap (62% vs 9% 1–2★) is ~1,900 fewer 1–2★ reviews over the period.*
2. **Start a retention program.** Send post-purchase campaigns timed around the 74-day median repurchase gap, with category-based cross-sell for the top categories. *Rough size: +1 percentage point of repeat customers ≈ 930 customers × R$160 AOV ≈ R$150k extra revenue over the period, with no acquisition cost.*
3. **Manage sellers on delivery and ratings.** Put the 47 at-risk sellers on improvement plans (late-shipment alerts, delisting thresholds), and protect the top 10% who carry two-thirds of revenue.
4. **Keep interest-free installments for high-ticket categories**, and test whether showing installment pricing raises AOV (an A/B test, not an assumption).

## Limitations

- **Delivered orders only.** Cancellations (625) and in-transit orders are excluded, so this is not a cancellation analysis.
- **No costs or margins** in the data, so "revenue" means sales value, not profit.
- **Data ends Aug 2018.** Recent cohorts have only a few months to show retention.
- **Multi-seller orders** (1,278) give every seller the order's delay and review.
- **Correlation, not causation.** Late delivery and bad reviews could share causes (product type, region); delay was not tested in a controlled way.
- Impact estimates are rough and use observed averages; treat them as an order of magnitude.

## How to run

Requires PostgreSQL (tested on 16), `psql`, and Python 3 for the charts.

```bash
git clone https://github.com/MarioOsama/olist-marketplace-analysis.git
cd olist-marketplace-analysis
# put the 9 Kaggle CSVs in csv_data/ (geolocation is optional)
createdb olist
./scripts/run_all.sh                 # schema -> load -> quality -> views -> Q1-Q6 -> validation -> results/*.csv
pip install -r requirements.txt
python scripts/make_charts.py        # reports/charts/*.png
```

`run_all.sh` rebuilds everything from an empty database in about a minute and stops if any of the 13 validation checks fails. It also rebuilds the dashboard data (`docs/assets/data.js`, needs Python) and runs the dashboard test (`node scripts/test_dashboard_metrics.js`, needs Node). To view the dashboard locally, open `docs/index.html` in a browser. You can open each `sql/q*.sql` in DBeaver to run the queries one at a time (the loading step uses psql's `\copy`, so run that step with psql).

## Repo structure

```
sql/                01_schema, 02_load, 03_quality, 04_base_views, q1–q6, 90_export, 99_validation,
                    91_dashboard_export, 92_dashboard_checks
results/            every result table as CSV
reports/            findings_memo.md, charts/, raw query outputs (*_output.txt)
scripts/            run_all.sh, make_charts.py, build_dashboard_data.py, test_dashboard_metrics.js
docs/               the dashboard (index.html + assets/), served by GitHub Pages; study_guide.md
data_quality.md     profiling findings and how each was handled
metric_dictionary.md
```
