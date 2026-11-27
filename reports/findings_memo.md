# Memo: What drove Olist's growth, and what's holding it back

**To:** Head of Marketplace · **From:** Mario Osama, Data Analyst · **Data:** 96,478 delivered orders, Sep 2016 – Aug 2018

## The short version

Olist more than doubled its sales in a year, but **all of that growth came from new customers**, and it stopped in 2018. Almost nobody buys twice, and **late deliveries are the clearest cause of bad reviews** in the data. Fixing delivery reliability and starting a retention program are the two biggest opportunities.

## What we found

**1. Growth was strong, then stalled.**
Sales for January–August 2018 were **R$8.5M, 2.4× the same months of 2017**. The average order stayed at about **R$160**, so growth came from more orders, not bigger orders. Since January 2018, monthly sales have stayed flat at about R$1.0–1.1M. The best single day was **Black Friday 2017: 1,147 orders**, about six times a normal day.

**2. Customers buy once and don't come back.**
Only **3 in 100 customers** ever placed a second order, and fewer than **1 in 100** return in any later month. Returning customers make up just **6% of sales**. Customers who do come back take a median of **74 days**.

**3. Late deliveries cause bad reviews.**
About **7%** of orders arrive after the date promised at checkout. Late orders average **2.3 stars vs 4.3** for on-time orders, and **62% of late orders get 1–2 stars** (vs 9%). Lateness jumped after the holiday peak (**19% of March 2018 orders** were late) and is worst in the North/Northeast (**12%**) and Rio de Janeiro (**12%**), vs 4.5% in São Paulo.

**4. A few places, categories and sellers carry the business.**
São Paulo state = **37%** of sales. **18 of 74 product categories = 80%** of sales. The **top 10% of sellers = 66%** of sales, and **47 sellers** with frequent late deliveries or low ratings handle **R$565k** of sales.

**5. Big purchases are paid in installments.**
Three in four orders are paid by credit card, and two-thirds of those are split into installments. Orders paid in 10+ installments average **R$411**, vs **R$101** for orders paid in full.

## What I recommend

| # | Action | Why | Rough impact |
|---|---|---|---|
| 1 | **Fix the delivery promise**: plan carrier capacity before Black Friday, and set realistic delivery dates in the North/Northeast and Rio | Late orders are the main source of 1–2★ reviews | Late rate 7% → 3% ≈ 1,900 fewer bad reviews per two years |
| 2 | **Start a retention program**: post-purchase emails timed around day 60–75, cross-sell in top categories | Growth now depends only on new customers | +1 point of repeat customers ≈ R$150k in sales |
| 3 | **Seller performance management**: improvement plans for the 47 at-risk sellers; protect the top sellers | A few sellers create most of the bad experiences and most of the sales | Protects R$565k at risk and the reviews attached to it |
| 4 | **Keep interest-free installments for high-ticket items** and A/B test showing installment prices | Big baskets go with installments | To be measured in the test |

## What this analysis can't tell us

No cost data, so this is about sales, not profit. Data ends August 2018. The link between late delivery and bad reviews is a strong pattern, not a controlled experiment. The impact numbers are rough estimates.

*Full analysis, SQL and validation: see the [README](../README.md).*
