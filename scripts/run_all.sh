#!/usr/bin/env bash
# Rebuild everything from an empty database:
#   schema -> load -> quality report -> metric views -> Q1..Q6 -> validation -> CSV export
#   -> dashboard data (docs/assets/data.js) -> dashboard test (JS vs SQL)
#
# Usage (from the repo root):
#   createdb olist            # once
#   ./scripts/run_all.sh      # or: DB=mydb ./scripts/run_all.sh
#
# Needs: psql on PATH, and the Kaggle CSVs in csv_data/ (see README).
# Optional: python3 (dashboard data) and node (dashboard test); skipped if missing.
set -euo pipefail

DB="${DB:-olist}"
cd "$(dirname "$0")/.."
mkdir -p results reports build

run() {
  echo ">> $1"
  psql -d "$DB" -v ON_ERROR_STOP=1 -q -X -f "$1" "${@:2}"
}

run sql/01_schema.sql > /dev/null
run sql/02_load.sql
run sql/03_quality.sql        > reports/03_quality_output.txt
run sql/04_base_views.sql     > /dev/null
for q in sql/q*.sql; do
  name=$(basename "$q" .sql)
  run "$q" > "reports/${name}_output.txt"
done
run sql/99_validation.sql     > reports/99_validation_output.txt
run sql/90_export.sql


echo
echo "Validation:"
grep -E 'PASS|FAIL' reports/99_validation_output.txt
if grep -q FAIL reports/99_validation_output.txt; then
  echo "!! at least one validation check failed" >&2
  exit 1
fi

# ---- dashboard (docs/index.html, published with GitHub Pages) ----
run sql/91_dashboard_export.sql
run sql/92_dashboard_checks.sql
if command -v python3 > /dev/null; then
  echo ">> scripts/build_dashboard_data.py"
  python3 scripts/build_dashboard_data.py
else
  echo "!! python3 not found: skipped docs/assets/data.js" >&2
fi
if command -v node > /dev/null; then
  echo ">> scripts/test_dashboard_metrics.js"
  node scripts/test_dashboard_metrics.js
else
  echo "!! node not found: skipped the dashboard test" >&2
fi
echo "Done. Results in results/, query outputs in reports/, dashboard in docs/."
