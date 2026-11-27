-- =====================================================================
-- 90_export.sql — save every result view to results/*.csv
-- Run from the repo root after the q*.sql files:
--     psql -d olist -v ON_ERROR_STOP=1 -f sql/90_export.sql
-- The chart script (scripts/make_charts.py) reads these CSVs.
-- =====================================================================

\copy (SELECT * FROM q1_monthly_performance)                 TO 'results/q1_monthly_performance.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q1_yoy_summary)                         TO 'results/q1_yoy_summary.csv'         WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q1_peak_days)                           TO 'results/q1_peak_days.csv'           WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q2_category_revenue)                    TO 'results/q2_category_revenue.csv'    WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q2_pareto_summary)                      TO 'results/q2_pareto_summary.csv'      WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q2_state_revenue)                       TO 'results/q2_state_revenue.csv'       WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q3_delay_buckets)                       TO 'results/q3_delay_buckets.csv'       WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q3_late_vs_ontime)                      TO 'results/q3_late_vs_ontime.csv'      WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q3_late_rate_by_month)                  TO 'results/q3_late_rate_by_month.csv'  WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q3_late_rate_by_state)                  TO 'results/q3_late_rate_by_state.csv'  WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q4_repeat_summary)                      TO 'results/q4_repeat_summary.csv'      WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q4_cohort_retention)                    TO 'results/q4_cohort_retention.csv'    WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q4_retention_curve)                     TO 'results/q4_retention_curve.csv'     WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q5_seller_segments ORDER BY revenue_rank) TO 'results/q5_seller_scorecard.csv'  WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q5_seller_concentration)                TO 'results/q5_seller_concentration.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q6_payment_types)                       TO 'results/q6_payment_types.csv'       WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM q6_installments)                        TO 'results/q6_installments.csv'        WITH (FORMAT csv, HEADER true)
