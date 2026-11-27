-- =====================================================================
-- 01_schema.sql — tables, primary keys and foreign keys
-- Run:  psql -d olist -v ON_ERROR_STOP=1 -f sql/01_schema.sql
--
-- Design notes
-- * One table per Kaggle CSV (the geolocation CSV is not loaded: none of
--   the six business questions needs latitude/longitude).
-- * Column names follow the CSVs, except two typos in the products file
--   ("lenght" -> "length"). COPY loads by position, so renaming is safe.
-- * Keys are declared so that bad joins fail loudly instead of silently
--   producing wrong numbers.
-- * Re-runnable: every table is dropped first.
-- =====================================================================

DROP TABLE IF EXISTS order_reviews, order_payments, order_items, orders,
                     products, sellers, customers, category_translation CASCADE;

-- One row per ORDER, not per person. The same person gets a new
-- customer_id on every order; customer_unique_id identifies the person.
CREATE TABLE customers (
    customer_id              TEXT PRIMARY KEY,
    customer_unique_id       TEXT NOT NULL,
    customer_zip_code_prefix TEXT,          -- text: keeps leading zeros
    customer_city            TEXT,
    customer_state           CHAR(2)
);

CREATE TABLE sellers (
    seller_id              TEXT PRIMARY KEY,
    seller_zip_code_prefix TEXT,
    seller_city            TEXT,
    seller_state           CHAR(2)
);

CREATE TABLE category_translation (
    product_category_name         TEXT PRIMARY KEY,   -- Portuguese
    product_category_name_english TEXT NOT NULL
);

CREATE TABLE products (
    product_id                 TEXT PRIMARY KEY,
    product_category_name      TEXT,       -- no FK: 2 categories are missing from the translation file
    product_name_length        INT,
    product_description_length INT,
    product_photos_qty         INT,
    product_weight_g           INT,
    product_length_cm          INT,
    product_height_cm          INT,
    product_width_cm           INT
);

CREATE TABLE orders (
    order_id                      TEXT PRIMARY KEY,
    customer_id                   TEXT NOT NULL REFERENCES customers (customer_id),
    order_status                  TEXT NOT NULL,
    order_purchase_timestamp      TIMESTAMP NOT NULL,
    order_approved_at             TIMESTAMP,
    order_delivered_carrier_date  TIMESTAMP,
    order_delivered_customer_date TIMESTAMP,
    order_estimated_delivery_date TIMESTAMP
);

-- One row per ITEM in an order (order_item_id = 1, 2, 3 ...).
-- An order with 2 units of the same product has 2 rows.
CREATE TABLE order_items (
    order_id            TEXT NOT NULL REFERENCES orders (order_id),
    order_item_id       INT  NOT NULL,
    product_id          TEXT NOT NULL REFERENCES products (product_id),
    seller_id           TEXT NOT NULL REFERENCES sellers (seller_id),
    shipping_limit_date TIMESTAMP,
    price               NUMERIC(10,2) NOT NULL,
    freight_value       NUMERIC(10,2) NOT NULL,
    PRIMARY KEY (order_id, order_item_id)
);

-- One row per PAYMENT. An order can be paid in several parts
-- (e.g. a voucher + a credit card), so order_id is not unique here.
CREATE TABLE order_payments (
    order_id             TEXT NOT NULL REFERENCES orders (order_id),
    payment_sequential   INT  NOT NULL,
    payment_type         TEXT NOT NULL,
    payment_installments INT  NOT NULL,
    payment_value        NUMERIC(10,2) NOT NULL,
    PRIMARY KEY (order_id, payment_sequential)
);

-- review_id alone is NOT unique in this dataset (the same review_id
-- appears on several orders), and some orders have several reviews.
-- The pair is unique, so it is the key.
CREATE TABLE order_reviews (
    review_id               TEXT NOT NULL,
    order_id                TEXT NOT NULL REFERENCES orders (order_id),
    review_score            SMALLINT NOT NULL CHECK (review_score BETWEEN 1 AND 5),
    review_comment_title    TEXT,
    review_comment_message  TEXT,
    review_creation_date    TIMESTAMP,
    review_answer_timestamp TIMESTAMP,
    PRIMARY KEY (review_id, order_id)
);

-- Indexes on the foreign keys the analysis joins on most
CREATE INDEX ON customers (customer_unique_id);
CREATE INDEX ON order_items (product_id);
CREATE INDEX ON order_items (seller_id);
CREATE INDEX ON order_reviews (order_id);
