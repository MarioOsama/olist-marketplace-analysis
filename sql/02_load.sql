-- =====================================================================
-- 02_load.sql — load the Kaggle CSVs with \copy
-- Run FROM THE REPO ROOT (paths are relative):
--     psql -d olist -v ON_ERROR_STOP=1 -f sql/02_load.sql
--
-- \copy is a psql command: it reads the file on YOUR machine and streams
-- it to the server, so it works without superuser rights. (DBeaver can't
-- run \copy; use psql for this step, or DBeaver's CSV import wizard.)
--
-- Load order matters because of the foreign keys:
-- parents (customers, sellers, products) before children (orders, items...).
-- FORMAT csv handles quoted fields and the line breaks inside review
-- comments, so the original reviews file loads without pre-cleaning.
-- =====================================================================

\copy category_translation FROM 'csv_data/product_category_name_translation.csv' WITH (FORMAT csv, HEADER true)
\copy customers            FROM 'csv_data/olist_customers_dataset.csv'         WITH (FORMAT csv, HEADER true)
\copy sellers              FROM 'csv_data/olist_sellers_dataset.csv'           WITH (FORMAT csv, HEADER true)
\copy products             FROM 'csv_data/olist_products_dataset.csv'          WITH (FORMAT csv, HEADER true)
\copy orders               FROM 'csv_data/olist_orders_dataset.csv'            WITH (FORMAT csv, HEADER true)
\copy order_items          FROM 'csv_data/olist_order_items_dataset.csv'       WITH (FORMAT csv, HEADER true)
\copy order_payments       FROM 'csv_data/olist_order_payments_dataset.csv'    WITH (FORMAT csv, HEADER true)
\copy order_reviews        FROM 'csv_data/olist_order_reviews_dataset.csv'     WITH (FORMAT csv, HEADER true)

ANALYZE;

-- Row counts. Expected (official Kaggle dataset):
-- customers 99,441 | sellers 3,095 | products 32,951 | orders 99,441
-- order_items 112,650 | order_payments 103,886 | order_reviews 99,224
-- category_translation 71
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers
UNION ALL SELECT 'sellers',              COUNT(*) FROM sellers
UNION ALL SELECT 'products',             COUNT(*) FROM products
UNION ALL SELECT 'orders',               COUNT(*) FROM orders
UNION ALL SELECT 'order_items',          COUNT(*) FROM order_items
UNION ALL SELECT 'order_payments',       COUNT(*) FROM order_payments
UNION ALL SELECT 'order_reviews',        COUNT(*) FROM order_reviews
UNION ALL SELECT 'category_translation', COUNT(*) FROM category_translation;
