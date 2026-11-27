# Data quality report

Every number below comes from [`sql/03_quality.sql`](sql/03_quality.sql). The full output is in
[`reports/03_quality_output.txt`](reports/03_quality_output.txt).

## Row counts (match the official Kaggle dataset)

| Table | Rows | Grain |
|---|---:|---|
| orders | 99,441 | one row per order |
| customers | 99,441 | one row per **order's customer record** (not per person) |
| order_items | 112,650 | one row per item in an order |
| order_payments | 103,886 | one row per payment (an order can have several) |
| order_reviews | 99,224 | one row per review |
| products | 32,951 | one row per product |
| sellers | 3,095 | one row per seller |
| category_translation | 71 | Portuguese → English category names |

The geolocation file (1M rows) was not loaded: none of the business questions needs coordinates.

## Findings and how each was handled

| # | Finding | Size | Handling |
|---|---|---:|---|
| 1 | **`customer_id` is per order, not per person.** 99,441 customer_ids but only 96,096 unique people. | 3,345 ids | Repeat and retention metrics use `customer_unique_id`. |
| 2 | Only 97% of orders are delivered (shipped 1,107, canceled 625, unavailable 609, invoiced 314, processing 301, created 5, approved 2). | 2,963 orders | Analysis scope = delivered orders. |
| 3 | Partial months at both ends: Sep 2016 (4 orders), **Nov 2016 (0 orders)**, Dec 2016 (1), Sep 2018 (16), Oct 2018 (4). | – | Trends and cohorts use Jan 2017 – Aug 2018. `generate_series` exposes the empty month. |
| 4 | Delivered orders with no delivery date. | 8 | Kept for revenue; excluded from delay metrics (`delay_days` is NULL). |
| 5 | Canceled orders that have a delivery date. | 6 | Excluded with all canceled orders. |
| 6 | Handed to the carrier *before* the order was approved. | 1,359 | Not used in any metric; noted as a source-system timestamp issue. |
| 7 | Orders with no items (all canceled/unavailable/created except 3). | 775 | No effect: every delivered order has items. |
| 8 | Orders with no payment record. | 1 (delivered) | Kept for revenue; excluded from payment analysis. |
| 9 | Orders never reviewed. | 768 | Excluded from review metrics only. |
| 10 | **Orders reviewed more than once.** | 547 | Keep the most recent review (`ROW_NUMBER`). Averaging or keeping all would weight these orders twice. |
| 11 | `review_id` reused on more than one order. | 789 ids | Primary key is (`review_id`, `order_id`). |
| 12 | Products without a category. | 610 products (1,537 delivered items, R$197,696) | Labeled `unknown` so revenue still reconciles. |
| 13 | Categories missing from the translation file: `pc_gamer`, `portateis_cozinha_e_preparadores_de_alimentos`. | 2 | Fall back to the Portuguese name. |
| 14 | Payment type `not_defined` (value 0) and 0 installments. | 3 + 2 rows | 0 installments treated as 1; `not_defined` never becomes a main payment type. |
| 15 | Free-shipping items (`freight_value = 0`). | 383 items | Valid; kept. |
| 16 | Payments ≠ items + freight for 299 delivered orders (mostly installment interest). | R$2,831 total | Revenue uses item prices + freight (see metric dictionary). |
| 17 | Review comments contain line breaks inside quoted fields. | – | `COPY ... FORMAT csv` parses them correctly, so the original file loads without pre-cleaning. |
| 18 | Column-name typos (`product_name_lenght`). | 2 columns | Renamed in the schema. |
| 19 | City names: already lower-case and trimmed. | 0 to fix | None needed. |

## Integrity enforced by the schema

Primary keys on every table and foreign keys from orders → customers, items → orders/products/sellers, and
payments/reviews → orders. The load succeeded with all constraints on, so there are no orphan items,
payments or reviews.
