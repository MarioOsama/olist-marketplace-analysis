/* =====================================================================
   metrics.js — every number on the dashboard is computed here.

   Pure functions, no DOM: the page calls them, and
   scripts/test_dashboard_metrics.js runs the same functions in Node and
   compares them with the SQL results, so the browser and SQL can't drift
   apart.

   Definitions are the ones in metric_dictionary.md:
   revenue = items + freight of delivered orders, late = delivered after
   the estimated date, customer = customer_unique_id, etc.

   Filter semantics
   - date:     purchase month between from..to (inclusive)
   - state:    customer state
   - category: orders that contain at least one item of that category;
               revenue = only that category's items
   - Breakdowns by state ignore the state filter, and breakdowns by
     category ignore the category filter (the selection is highlighted
     instead), so you can still compare against the rest.
   ===================================================================== */
(function (root) {
  "use strict";

  const DELAY_BUCKETS = [
    { key: "early", label: "Early", test: (d) => d <= -1 },
    { key: "ontime", label: "On the estimated day", test: (d) => d === 0 },
    { key: "l1", label: "1–3 days late", test: (d) => d >= 1 && d <= 3 },
    { key: "l4", label: "4–7 days late", test: (d) => d >= 4 && d <= 7 },
    { key: "l8", label: "8+ days late", test: (d) => d >= 8 },
  ];
  const INSTALLMENT_BUCKETS = [
    { label: "1 (paid in full)", max: 1 },
    { label: "2–3", max: 3 },
    { label: "4–6", max: 6 },
    { label: "7–9", max: 9 },
    { label: "10+", max: Infinity },
  ];

  /* ---------- model: decode once ---------- */
  function init(data) {
    const o = data.orders;
    const n = o.day.length;
    const epoch = new Date(data.meta.epoch + "T00:00:00Z");
    const maxDay = Math.max.apply(null, o.day);
    // month index per day (0 = Sep 2016)
    const dayMonth = new Int16Array(maxDay + 1);
    const months = [];
    for (let d = 0; d <= maxDay; d++) {
      const dt = new Date(epoch.getTime() + d * 86400000);
      const key = dt.toISOString().slice(0, 7);
      if (!months.length || months[months.length - 1] !== key) months.push(key);
      dayMonth[d] = months.length - 1;
    }
    const month = new Int16Array(n);
    for (let i = 0; i < n; i++) month[i] = dayMonth[o.day[i]];
    // multi-category orders: index -> [[cat, cents], ...]
    const multi = new Map();
    for (const k in data.multi) multi.set(+k, data.multi[k]);
    let maxCust = 0;
    for (let i = 0; i < n; i++) if (o.cust[i] > maxCust) maxCust = o.cust[i];
    return { data, o, n, months, month, multi, epoch, nCust: maxCust + 1, dims: data.dims };
  }

  function dayToISO(model, day) {
    return new Date(model.epoch.getTime() + day * 86400000).toISOString().slice(0, 10);
  }

  /* ---------- filtering ----------
     Returns {idx, val}: the orders in scope and the revenue (cents) of each
     order that counts under the filter. */
  function select(model, f, ignore) {
    ignore = ignore || {};
    const { o, n, month, multi } = model;
    const from = f.from == null ? 0 : f.from;
    const to = f.to == null ? model.months.length - 1 : f.to;
    const st = ignore.state || f.state == null ? -1 : f.state;
    const cat = ignore.category || f.category == null ? -1 : f.category;
    const idx = [];
    const val = [];
    for (let i = 0; i < n; i++) {
      const m = month[i];
      if (m < from || m > to) continue;
      if (st !== -1 && o.state[i] !== st) continue;
      if (cat === -1) { idx.push(i); val.push(o.rev[i]); continue; }
      const c = o.cat[i];
      if (c === cat) { idx.push(i); val.push(o.rev[i]); continue; }
      if (c === -1) {
        const parts = multi.get(i);
        for (let k = 0; k < parts.length; k++) {
          if (parts[k][0] === cat) { idx.push(i); val.push(parts[k][1]); break; }
        }
      }
    }
    return { idx, val };
  }

  /* ---------- small helpers ---------- */
  const sum = (a) => { let s = 0; for (let i = 0; i < a.length; i++) s += a[i]; return s; };
  const median = (arr) => {
    if (!arr.length) return null;
    const a = Float64Array.from(arr).sort();
    const h = a.length >> 1;
    return a.length % 2 ? a[h] : (a[h - 1] + a[h]) / 2;   // = PERCENTILE_CONT(0.5)
  };
  const pct = (a, b) => (b ? (100 * a) / b : null);
  const growth = (cur, prev) => (prev ? (100 * (cur - prev)) / prev : null);

  /* ---------- KPIs ---------- */
  function kpis(model, sel) {
    const { o } = model;
    const { idx, val } = sel;
    const orders = idx.length;
    const revenue = sum(val) / 100;
    const perCust = new Map();     // cust -> {n, days:Set, rev}
    let withDate = 0, late = 0, rated = 0, scoreSum = 0, low = 0;
    for (let k = 0; k < idx.length; k++) {
      const i = idx[k];
      let c = perCust.get(o.cust[i]);
      if (!c) { c = { n: 0, days: new Set(), rev: 0 }; perCust.set(o.cust[i], c); }
      c.n++; c.days.add(o.day[i]); c.rev += val[k];
      if (o.delay[i] !== null) { withDate++; if (o.delay[i] > 0) late++; }
      if (o.review[i] > 0) { rated++; scoreSum += o.review[i]; if (o.review[i] <= 2) low++; }
    }
    let rep = 0, repDays = 0, repRev = 0;
    perCust.forEach((c) => { if (c.n >= 2) { rep++; repRev += c.rev; } if (c.days.size >= 2) repDays++; });
    const customers = perCust.size;
    return {
      revenue, orders, customers,
      aov: orders ? revenue / orders : null,
      repeatRate: pct(rep, customers),
      repeatRateDays: pct(repDays, customers),
      repeatCustomers: rep,
      repeatRevenueShare: pct(repRev / 100, revenue),
      lateRate: pct(late, withDate), lateOrders: late, ordersWithDate: withDate,
      avgReview: rated ? scoreSum / rated : null,
      lowReviewShare: pct(low, rated), ratedOrders: rated,
    };
  }

  /* ---------- monthly trend (gap-free, like generate_series) ---------- */
  function monthly(model, f) {
    // compute over ALL months with state/category filters, so MoM/YoY can
    // look back before the selected start month; then slice to the range
    const sel = select(model, { state: f.state, category: f.category });
    const M = model.months.length;
    const orders = new Array(M).fill(0), rev = new Array(M).fill(0);
    for (let k = 0; k < sel.idx.length; k++) {
      const m = model.month[sel.idx[k]];
      orders[m]++; rev[m] += sel.val[k];
    }
    const from = f.from == null ? 0 : f.from, to = f.to == null ? M - 1 : f.to;
    const rows = [];
    let running = 0;
    for (let m = from; m <= to; m++) {
      const r = rev[m] / 100;
      running += r;
      const win = [];
      for (let j = Math.max(from, m - 2); j <= m; j++) win.push(rev[j] / 100);
      rows.push({
        month: model.months[m], m,
        orders: orders[m], revenue: r,
        aov: orders[m] ? r / orders[m] : null,
        revenueMoM: m > 0 ? growth(r, rev[m - 1] / 100) : null,
        ordersMoM: m > 0 ? growth(orders[m], orders[m - 1]) : null,
        revenueYoY: m >= 12 ? growth(r, rev[m - 12] / 100) : null,
        revenue3m: sum(win) / win.length,
        running,
        // Sep–Dec 2016 are incomplete in the source data (Nov 2016 has no orders)
        partial: model.months[m] < "2017-01",
      });
    }
    return rows;
  }

  /* Jan–Aug 2018 vs Jan–Aug 2017 (ignores the date filter: like for like) */
  function yoy(model, f) {
    const sel = select(model, { state: f.state, category: f.category });
    const agg = { 2017: { orders: 0, rev: 0 }, 2018: { orders: 0, rev: 0 } };
    for (let k = 0; k < sel.idx.length; k++) {
      const key = model.months[model.month[sel.idx[k]]];
      const y = +key.slice(0, 4), mo = +key.slice(5, 7);
      if ((y === 2017 || y === 2018) && mo <= 8) { agg[y].orders++; agg[y].rev += sel.val[k]; }
    }
    const a = agg[2017], b = agg[2018];
    return {
      rev2017: a.rev / 100, rev2018: b.rev / 100, orders2017: a.orders, orders2018: b.orders,
      aov2017: a.orders ? a.rev / 100 / a.orders : null, aov2018: b.orders ? b.rev / 100 / b.orders : null,
      revenueGrowth: growth(b.rev, a.rev), ordersGrowth: growth(b.orders, a.orders),
      multiple: a.rev ? b.rev / a.rev : null,
    };
  }

  function peakDays(model, sel, top) {
    const by = new Map();
    for (let k = 0; k < sel.idx.length; k++) {
      const d = model.o.day[sel.idx[k]];
      const e = by.get(d) || { orders: 0, rev: 0 };
      e.orders++; e.rev += sel.val[k]; by.set(d, e);
    }
    const rows = [...by.entries()].map(([d, e]) => ({ day: dayToISO(model, d), orders: e.orders, revenue: e.rev / 100 }));
    rows.sort((a, b) => b.orders - a.orders || (a.day < b.day ? -1 : 1));
    const ordersSorted = rows.map((r) => r.orders);
    return { top: rows.slice(0, top || 10), medianDay: median(ordersSorted), days: rows.length };
  }

  /* ---------- categories (ignores the category filter) ---------- */
  function categories(model, f) {
    const sel = select(model, f, { category: true });
    const { o, multi } = model;
    const C = model.dims.categories.length;
    const rev = new Float64Array(C), ord = new Int32Array(C);
    for (let k = 0; k < sel.idx.length; k++) {
      const i = sel.idx[k];
      const c = o.cat[i];
      if (c !== -1) { rev[c] += o.rev[i]; ord[c]++; }
      else for (const [cc, cents] of multi.get(i)) { rev[cc] += cents; ord[cc]++; }
    }
    const total = sum(rev);
    const rows = [];
    for (let c = 0; c < C; c++) if (ord[c]) rows.push({ c, category: model.dims.categories[c], revenue: rev[c] / 100, orders: ord[c] });
    rows.sort((a, b) => b.revenue - a.revenue || (a.category < b.category ? -1 : 1));
    let cum = 0;
    rows.forEach((r, i) => {
      cum += r.revenue * 100;
      r.rank = i + 1;
      r.share = pct(r.revenue * 100, total);
      r.cumShare = pct(cum, total);
    });
    const n80 = (rows.find((r) => r.cumShare >= 80 - 1e-9) || { rank: rows.length }).rank;
    const top10 = rows.slice(0, 10).reduce((s, r) => s + r.share, 0);
    return { rows, total: total / 100, n80, top10Share: top10, count: rows.length };
  }

  /* ---------- states (ignores the state filter) ---------- */
  function states(model, f) {
    const sel = select(model, f, { state: true });
    const { o } = model;
    const S = model.dims.states.length;
    const acc = Array.from({ length: S }, () => ({ orders: 0, rev: 0, cust: new Set(), wd: 0, late: 0, dtd: 0, rated: 0, score: 0 }));
    for (let k = 0; k < sel.idx.length; k++) {
      const i = sel.idx[k], a = acc[o.state[i]];
      a.orders++; a.rev += sel.val[k]; a.cust.add(o.cust[i]);
      if (o.delay[i] !== null) { a.wd++; if (o.delay[i] > 0) a.late++; a.dtd += o.dtd[i]; }
      if (o.review[i] > 0) { a.rated++; a.score += o.review[i]; }
    }
    const total = acc.reduce((s, a) => s + a.rev, 0);
    const rows = acc.map((a, s) => ({
      s, state: model.dims.states[s], orders: a.orders, customers: a.cust.size,
      revenue: a.rev / 100, aov: a.orders ? a.rev / 100 / a.orders : null,
      share: pct(a.rev, total), lateRate: pct(a.late, a.wd), avgDays: a.wd ? a.dtd / a.wd : null,
      avgReview: a.rated ? a.score / a.rated : null, ordersWithDate: a.wd,
    })).filter((r) => r.orders > 0);
    rows.sort((a, b) => b.revenue - a.revenue);
    let cum = 0;
    rows.forEach((r, i) => { cum += r.revenue * 100; r.rank = i + 1; r.cumShare = pct(cum, total); });
    return { rows, total: total / 100 };
  }

  /* ---------- delivery vs reviews ---------- */
  function delivery(model, sel) {
    const { o } = model;
    const B = DELAY_BUCKETS.map((b) => ({ key: b.key, label: b.label, orders: 0, score: 0, low: 0, five: 0 }));
    const lv = { late: { orders: 0, score: 0, low: 0, dtd: 0 }, ok: { orders: 0, score: 0, low: 0, dtd: 0 } };
    let sx = 0, sy = 0, sxx = 0, syy = 0, sxy = 0, n = 0;
    for (let k = 0; k < sel.idx.length; k++) {
      const i = sel.idx[k], d = o.delay[i], r = o.review[i];
      if (d === null || r === 0) continue;
      const b = B[DELAY_BUCKETS.findIndex((x) => x.test(d))];
      b.orders++; b.score += r; if (r <= 2) b.low++; if (r === 5) b.five++;
      const g = d > 0 ? lv.late : lv.ok;
      g.orders++; g.score += r; if (r <= 2) g.low++; g.dtd += o.dtd[i];
      n++; sx += d; sy += r; sxx += d * d; syy += r * r; sxy += d * r;
    }
    const denom = Math.sqrt((n * sxx - sx * sx) * (n * syy - sy * sy));
    const fin = (g) => ({ orders: g.orders, share: pct(g.orders, n), avgReview: g.orders ? g.score / g.orders : null,
      lowShare: pct(g.low, g.orders), fiveShare: g.five == null ? undefined : pct(g.five, g.orders),
      avgDays: g.dtd == null ? undefined : (g.orders ? g.dtd / g.orders : null) });
    return {
      buckets: B.map((b) => Object.assign({ key: b.key, label: b.label }, fin(b))),
      late: fin(lv.late), onTime: fin(lv.ok),
      corr: denom ? (n * sxy - sx * sy) / denom : null,
      rated: n,
    };
  }

  function lateByMonth(model, f) {
    const sel = select(model, f);
    const M = model.months.length;
    const wd = new Array(M).fill(0), late = new Array(M).fill(0), dtd = new Array(M).fill(0);
    for (const i of sel.idx) {
      if (model.o.delay[i] === null) continue;
      const m = model.month[i];
      wd[m]++; dtd[m] += model.o.dtd[i]; if (model.o.delay[i] > 0) late[m]++;
    }
    const from = f.from == null ? 0 : f.from, to = f.to == null ? M - 1 : f.to;
    const rows = [];
    for (let m = from; m <= to; m++) rows.push({ month: model.months[m], orders: wd[m], lateRate: pct(late[m], wd[m]), avgDays: wd[m] ? dtd[m] / wd[m] : null });
    return rows;
  }

  /* ---------- payments ---------- */
  function payments(model, sel) {
    const { o } = model;
    const P = model.dims.payTypes;
    const g = P.map(() => ({ vals: [], inst: 0 }));
    const cc = INSTALLMENT_BUCKETS.map(() => []);
    const ccIdx = P.indexOf("credit_card");
    let ccN = 0, sx = 0, sy = 0, sxx = 0, syy = 0, sxy = 0;
    for (let k = 0; k < sel.idx.length; k++) {
      const i = sel.idx[k];
      if (o.inst[i] < 0) continue;                 // the 1 order with no payment
      const v = sel.val[k] / 100;
      g[o.pay[i]].vals.push(v); g[o.pay[i]].inst += o.inst[i];
      if (o.pay[i] === ccIdx) {
        const x = o.inst[i];
        cc[INSTALLMENT_BUCKETS.findIndex((b) => Math.max(1, x) <= b.max)].push(v);
        ccN++; sx += x; sy += v; sxx += x * x; syy += v * v; sxy += x * v;
      }
    }
    const totalOrders = g.reduce((s, x) => s + x.vals.length, 0);
    const totalRev = g.reduce((s, x) => s + sum(x.vals), 0);
    const types = g.map((x, p) => ({
      type: P[p], orders: x.vals.length, share: pct(x.vals.length, totalOrders),
      revenue: sum(x.vals), revShare: pct(sum(x.vals), totalRev),
      aov: x.vals.length ? sum(x.vals) / x.vals.length : null, median: median(x.vals),
      avgInstallments: x.vals.length ? x.inst / x.vals.length : null,
    })).filter((t) => t.orders > 0 && t.type !== "unknown").sort((a, b) => b.orders - a.orders);
    const ccRev = cc.reduce((s, a) => s + sum(a), 0);
    const inst = cc.map((a, b) => ({
      label: INSTALLMENT_BUCKETS[b].label, orders: a.length, share: pct(a.length, ccN),
      aov: a.length ? sum(a) / a.length : null, median: median(a), revShare: pct(sum(a), ccRev),
    }));
    const denom = Math.sqrt((ccN * sxx - sx * sx) * (ccN * syy - sy * sy));
    const multiInst = inst.slice(1).reduce((s, b) => s + b.orders, 0);
    return { types, inst, corr: denom ? (ccN * sxy - sx * sy) / denom : null, ccOrders: ccN, ccRevenue: ccRev,
             ccShare: pct(ccN, totalOrders), multiInstallmentShare: pct(multiInst, ccN) };
  }

  /* ---------- what-if calculators (decision cards) ---------- */
  // 1. Delivery: bring the late rate down to `target` %.
  function whatIfDelivery(k, d, target) {
    const cur = k.lateRate || 0;
    const t = Math.min(target, cur);
    const avoidedLate = ((cur - t) / 100) * k.ordersWithDate;
    const gap = ((d.late.lowShare || 0) - (d.onTime.lowShare || 0)) / 100;   // extra 1–2★ share when late
    const reviewedShare = d.rated / Math.max(1, k.ordersWithDate);
    const fewerLow = avoidedLate * reviewedShare * gap;
    const scoreGain = (d.onTime.avgReview || 0) - (d.late.avgReview || 0);
    const newAvg = k.avgReview + (avoidedLate * reviewedShare * scoreGain) / Math.max(1, k.ratedOrders);
    return { avoidedLate, fewerLow, newAvg, current: cur, target: t };
  }
  // 2. Retention: +pp percentage points of customers make one more order.
  function whatIfRetention(k, pp, monthsInRange) {
    const extraCustomers = (pp / 100) * k.customers;
    const extraRevenue = extraCustomers * (k.aov || 0);
    return { extraCustomers, extraRevenue, perMonth: monthsInRange ? extraRevenue / monthsInRange : null,
             newRepeatRate: (k.repeatRate || 0) + pp };
  }
  // 3. Sellers: share (0–1) of at-risk sellers brought to the platform's late rate.
  function whatIfSellers(seg, share) {
    const all = Object.values(seg);
    const platformLate = all.reduce((s, x) => s + x.late_seller_orders, 0) / all.reduce((s, x) => s + x.seller_orders_with_date, 0);
    const r = seg["At risk"];
    const excess = r.late_seller_orders - platformLate * r.seller_orders_with_date;
    return { avoidedLate: share * excess, revenueCovered: share * r.revenue, platformLate: platformLate * 100,
             atRiskLate: (100 * r.late_seller_orders) / r.seller_orders_with_date, sellers: r.sellers };
  }
  // 4. Installments: revenue at stake if a test lifts card AOV by `uplift` %.
  function whatIfInstallments(p, uplift) {
    return { revenueAtStake: (p.ccRevenue * uplift) / 100 };
  }

  const api = { init, select, kpis, monthly, yoy, peakDays, categories, states, delivery, lateByMonth,
                payments, whatIfDelivery, whatIfRetention, whatIfSellers, whatIfInstallments,
                DELAY_BUCKETS, INSTALLMENT_BUCKETS, median };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else root.OlistMetrics = api;
})(typeof window !== "undefined" ? window : this);
