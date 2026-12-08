"""Pack the SQL exports into docs/assets/data.js for the dashboard.

Usage (repo root, after sql/91_dashboard_export.sql has written build/*.csv):
    python scripts/build_dashboard_data.py

Output is column-oriented (one array per field, small integer codes instead
of repeated strings) so ~96k orders fit in about 2 MB. It's a .js file
(window.OLIST_DATA = {...}) rather than .json so the page also works when
opened straight from disk, where browsers block fetch() of local files.
"""
import csv
import json
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
RESULTS = ROOT / "results"
OUT = ROOT / "docs" / "assets" / "data.js"

EPOCH = date(2016, 9, 1)   # day 0 = first month of data


def read(path):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def cents(x):
    return int(round(float(x) * 100))


def opt_int(x, missing):
    return missing if x in ("", None) else int(float(x))


def main():
    orders = read(BUILD / "dash_orders.csv")
    cats = read(BUILD / "dash_order_categories.csv")

    states = sorted({r["customer_state"] for r in orders})
    pay_types = sorted({r["payment_type"] for r in orders})
    categories = sorted({r["category"] for r in cats})
    s_idx = {s: i for i, s in enumerate(states)}
    p_idx = {p: i for i, p in enumerate(pay_types)}
    c_idx = {c: i for i, c in enumerate(categories)}

    # order_key is 1..N and the file is sorted by it, so row i = order_key i+1
    assert [int(r["order_key"]) for r in orders] == list(range(1, len(orders) + 1))

    cols = {k: [] for k in ("day", "state", "cust", "rev", "delay", "dtd", "review", "pay", "inst")}
    for r in orders:
        y, m, d = map(int, r["purchase_date"].split("-"))
        cols["day"].append((date(y, m, d) - EPOCH).days)
        cols["state"].append(s_idx[r["customer_state"]])
        cols["cust"].append(int(r["customer_key"]) - 1)
        cols["rev"].append(cents(r["revenue"]))
        cols["delay"].append(opt_int(r["delay_days"], None))
        cols["dtd"].append(opt_int(r["days_to_deliver"], None))
        cols["review"].append(opt_int(r["review_score"], 0))      # 0 = no review
        cols["pay"].append(p_idx[r["payment_type"]])
        cols["inst"].append(opt_int(r["installments"], -1))      # -1 = no payment

    # Category: one code per order; orders with 2+ categories get -1 and an
    # exact split in `multi` (order index -> [[category, revenue cents], ...])
    by_order = {}
    for r in cats:
        by_order.setdefault(int(r["order_key"]) - 1, []).append((c_idx[r["category"]], cents(r["revenue"])))
    cat_col, multi = [], {}
    for i in range(len(orders)):
        parts = by_order[i]
        if len(parts) == 1:
            cat_col.append(parts[0][0])
        else:
            cat_col.append(-1)
            multi[i] = [list(p) for p in parts]
            assert sum(p[1] for p in parts) == cols["rev"][i], f"split != order revenue for {i}"
    cols["cat"] = cat_col

    # Panels that use the whole dataset (not re-filtered), straight from SQL results
    cohorts = [
        {"cohort": r["cohort_month"], "size": int(r["cohort_size"]), "m": int(r["month_number"]),
         "active": int(r["active_customers"]), "pct": float(r["retention_pct"])}
        for r in read(RESULTS / "q4_cohort_retention.csv")
    ]
    sellers = read(RESULTS / "q5_seller_scorecard.csv")
    seg_summary = {}
    for r in sellers:
        s = seg_summary.setdefault(r["segment"], {"sellers": 0, "revenue": 0.0})
        s["sellers"] += 1
        s["revenue"] += float(r["revenue"])
    for r in read(BUILD / "dash_seller_risk.csv"):
        seg_summary[r["segment"]].update(
            seller_orders=int(r["seller_orders"]),
            seller_orders_with_date=int(r["seller_orders_with_date"]),
            late_seller_orders=int(r["late_seller_orders"]))
    at_risk = sorted(
        ({"seller": r["seller_id"][:8], "state": r["seller_state"], "orders": int(r["orders"]),
          "revenue": float(r["revenue"]), "late": float(r["late_rate_pct"]),
          "review": float(r["avg_review"]), "rank": int(r["revenue_rank"])}
         for r in sellers if r["segment"] == "At risk"),
        key=lambda x: -x["revenue"])
    deciles = [{"decile": int(r["revenue_decile"]), "sellers": int(r["sellers"]),
                "revenue": float(r["revenue"]), "share": float(r["revenue_share_pct"])}
               for r in read(RESULTS / "q5_seller_concentration.csv")]
    rep = read(RESULTS / "q4_repeat_summary.csv")[0]
    curve = [{"m": int(r["month_number"]), "pct": float(r["weighted_retention_pct"]),
              "cohorts": int(r["cohorts_included"])}
             for r in read(RESULTS / "q4_retention_curve.csv")]

    data = {
        "meta": {
            "source": "Brazilian E-Commerce Public Dataset by Olist (Kaggle, CC BY-NC-SA 4.0)",
            "epoch": EPOCH.isoformat(),
            "orders": len(orders),
            "built": date.today().isoformat(),
        },
        "dims": {"states": states, "payTypes": pay_types, "categories": categories},
        "orders": cols,
        "multi": multi,
        "cohorts": cohorts,
        "retention": {"curve": curve, "medianDaysTo2nd": float(rep["median_days_to_2nd_purchase"])},
        "sellers": {"segments": seg_summary, "atRisk": at_risk, "deciles": deciles},
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(data, separators=(",", ":"))
    OUT.write_text("/* Generated by scripts/build_dashboard_data.py — do not edit by hand. */\n"
                   f"window.OLIST_DATA={payload};\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {OUT.stat().st_size / 1e6:.2f} MB, "
          f"{len(orders):,} orders, {len(multi):,} multi-category orders")


if __name__ == "__main__":
    main()
