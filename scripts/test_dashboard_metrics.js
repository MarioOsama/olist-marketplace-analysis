/* Check that the dashboard's JavaScript gives the same numbers as SQL.

   Usage (repo root, after run_all.sh has produced results/ and build/):
       node scripts/test_dashboard_metrics.js

   1. Unfiltered numbers vs results/*.csv (Q1–Q6)
   2. Filtered numbers vs build/dash_checks.csv (sql/92_dashboard_checks.sql)
   Exits with code 1 if anything differs. */
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const ROOT = path.resolve(__dirname, "..");
const ctx = { window: {} };
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(ROOT, "docs/assets/data.js"), "utf8"), ctx);
const M = require(path.join(ROOT, "docs/assets/metrics.js"));
const model = M.init(ctx.window.OLIST_DATA);

function csv(file) {
  const [head, ...lines] = fs.readFileSync(path.join(ROOT, file), "utf8").trim().split("\n");
  const cols = head.split(",");
  return lines.map((l) => Object.fromEntries(l.split(",").map((v, i) => [cols[i], v])));
}

let fails = 0, passes = 0;
function check(name, actual, expected, tol) {
  const a = Number(actual), e = Number(expected);
  const ok = Math.abs(a - e) <= (tol == null ? 0.01 : tol);
  if (ok) passes++; else { fails++; console.log(`FAIL ${name}: js=${a} sql=${e}`); }
}
const monthIdx = (iso) => model.months.indexOf(iso.slice(0, 7));
const catIdx = (c) => model.dims.categories.indexOf(c);
const stIdx = (s) => model.dims.states.indexOf(s);

/* ---------- 1. unfiltered vs Q1–Q6 results ---------- */
const F = {};
const sel = M.select(model, F);
const k = M.kpis(model, sel);
const q4 = csv("results/q4_repeat_summary.csv")[0];
check("customers", k.customers, q4.customers, 0);
check("repeat rate", k.repeatRate, q4.repeat_rate_orders_pct, 0.005);
check("repeat rate (days)", k.repeatRateDays, q4.repeat_rate_distinct_days_pct, 0.005);
check("repeat revenue share", k.repeatRevenueShare, q4.revenue_share_repeat_customers_pct, 0.005);

const q1 = csv("results/q1_monthly_performance.csv");
const mon = M.monthly(model, { from: monthIdx("2017-01"), to: monthIdx("2018-08") });
q1.forEach((r, i) => {
  check(`Q1 ${r.month} orders`, mon[i].orders, r.orders, 0);
  check(`Q1 ${r.month} revenue`, mon[i].revenue, r.revenue);
  if (r.revenue_mom_pct) check(`Q1 ${r.month} MoM`, mon[i].revenueMoM, r.revenue_mom_pct, 0.051);
  if (r.revenue_yoy_pct) check(`Q1 ${r.month} YoY`, mon[i].revenueYoY, r.revenue_yoy_pct, 0.051);
  check(`Q1 ${r.month} 3m avg`, mon[i].revenue3m, r.revenue_3m_avg);
  check(`Q1 ${r.month} running`, mon[i].running, r.running_revenue, 0.05);
});
const yy = M.yoy(model, F);
const q1y = csv("results/q1_yoy_summary.csv");
check("YoY 2017 revenue", yy.rev2017, q1y[0].revenue);
check("YoY 2018 revenue", yy.rev2018, q1y[1].revenue);
const pk = M.peakDays(model, sel, 10);
csv("results/q1_peak_days.csv").forEach((r, i) => check(`peak day ${i + 1} orders`, pk.top[i].orders, r.orders, 0));

const cat = M.categories(model, F);
const q2c = csv("results/q2_category_revenue.csv");
q2c.forEach((r) => {
  const row = cat.rows.find((x) => x.category === r.category);
  check(`Q2 ${r.category} revenue`, row.revenue, r.revenue);
  check(`Q2 ${r.category} orders`, row.orders, r.orders, 0);
  check(`Q2 ${r.category} rank`, row.rank, r.revenue_rank, 0);
});
const q2p = csv("results/q2_pareto_summary.csv")[0];
check("Q2 categories to 80%", cat.n80, q2p.categories_to_reach_80pct, 0);
check("Q2 top-10 share", cat.top10Share, q2p.top10_share_pct, 0.06);

const st = M.states(model, F);
csv("results/q2_state_revenue.csv").forEach((r) => {
  const row = st.rows.find((x) => x.state === r.customer_state);
  check(`Q2 ${r.customer_state} revenue`, row.revenue, r.revenue);
  check(`Q2 ${r.customer_state} customers`, row.customers, r.customers, 0);
});

const d = M.delivery(model, sel);
csv("results/q3_delay_buckets.csv").forEach((r, i) => {
  check(`Q3 ${r.delay_bucket} orders`, d.buckets[i].orders, r.orders, 0);
  check(`Q3 ${r.delay_bucket} avg review`, d.buckets[i].avgReview, r.avg_review_score, 0.005);
  check(`Q3 ${r.delay_bucket} %1-2★`, d.buckets[i].lowShare, r.pct_1_2_stars, 0.05);
});
const q3l = csv("results/q3_late_vs_ontime.csv");
check("Q3 correlation", d.corr, q3l[0].corr_delay_vs_score, 0.0005);
check("Q3 late avg review", d.late.avgReview, q3l.find((r) => r.delivery === "Late").avg_review_score, 0.005);
csv("results/q3_late_rate_by_month.csv").forEach((r) => {
  const row = M.lateByMonth(model, F).find((x) => x.month === r.purchase_month.slice(0, 7));
  check(`Q3 late ${r.purchase_month}`, row.lateRate, r.late_rate_pct, 0.05);
});

const p = M.payments(model, sel);
csv("results/q6_payment_types.csv").forEach((r) => {
  const row = p.types.find((x) => x.type === r.payment_type);
  check(`Q6 ${r.payment_type} orders`, row.orders, r.orders, 0);
  check(`Q6 ${r.payment_type} aov`, row.aov, r.aov, 0.005);
  check(`Q6 ${r.payment_type} median`, row.median, r.median_order_value, 0.005);
});
csv("results/q6_installments.csv").forEach((r, i) => {
  check(`Q6 inst ${r.installments_bucket} orders`, p.inst[i].orders, r.orders, 0);
  check(`Q6 inst ${r.installments_bucket} aov`, p.inst[i].aov, r.aov, 0.005);
  check(`Q6 inst ${r.installments_bucket} median`, p.inst[i].median, r.median_order_value, 0.0051);
});
check("Q6 correlation", p.corr, csv("results/q6_installments.csv")[0].corr_installments_vs_value, 0.0005);

/* ---------- 2. filtered scenarios vs SQL ---------- */
const scen = {
  "all": {},
  "state=RJ": { state: stIdx("RJ") },
  "category=health_beauty": { category: catIdx("health_beauty") },
  "2018 Jan-Aug; state=SP": { from: monthIdx("2018-01"), to: monthIdx("2018-08"), state: stIdx("SP") },
  "state=MG; category=watches_gifts; 2017": { from: monthIdx("2017-01"), to: monthIdx("2017-12"), state: stIdx("MG"), category: catIdx("watches_gifts") },
};
const expected = csv("build/dash_checks.csv");   // scenario names contain no commas
let scenarioChecks = 0;
for (const [name, f] of Object.entries(scen)) {
  const kk = M.kpis(model, M.select(model, f));
  const map = { revenue: kk.revenue, orders: kk.orders, customers: kk.customers,
                repeat_rate: kk.repeatRate, late_rate: kk.lateRate, avg_review: kk.avgReview };
  expected.filter((r) => r.scenario === name).forEach((r) => {
    scenarioChecks++;
    check(`[${name}] ${r.metric}`, map[r.metric], r.value, r.metric === "revenue" ? 0.01 : 0.0001);
  });
}
// guard against silently skipping scenarios (5 scenarios x 6 metrics)
check("filtered checks executed", scenarioChecks, Object.keys(scen).length * 6, 0);

console.log(`${passes} checks passed, ${fails} failed`);
process.exit(fails ? 1 : 0);
