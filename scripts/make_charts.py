"""Build the README charts from the CSVs in results/.

Usage (from the repo root, after scripts/run_all.sh):
    pip install -r requirements.txt
    python scripts/make_charts.py

Each chart answers one business question, and its title states the finding.
Reads only results/*.csv, so no database connection is needed.
"""
from pathlib import Path

import matplotlib.pyplot as plt
import matplotlib.ticker as mtick
import pandas as pd
from matplotlib.colors import LinearSegmentedColormap

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"
OUT = ROOT / "reports" / "charts"
OUT.mkdir(parents=True, exist_ok=True)

# Palette: one accent hue for "the thing to look at", gray for context.
BLUE = "#257de0"        # categorical slot 1
ORANGE = "#f47230"      # categorical slot 2
GRAY = "#b8b8b3"
TEXT = "#191919"
TEXT_2 = "#666666"
GRID = "#e6e5e0"
SEQ_BLUE = ["#ffffff", "#cce3fd", "#9dc8f7", "#6aabf1", "#338ced", "#2370cd", "#1757ac", "#0e3d7e"]

plt.rcParams.update({
    "font.family": ["Inter", "DejaVu Sans"],
    "font.size": 10,
    "axes.edgecolor": GRID,
    "axes.labelcolor": TEXT_2,
    "axes.titlesize": 13,
    "axes.titleweight": "semibold",
    "axes.titlecolor": TEXT,
    "axes.titlelocation": "left",
    "axes.titlepad": 14,
    "axes.spines.top": False,
    "axes.spines.right": False,
    "axes.grid": True,
    "grid.color": GRID,
    "grid.linewidth": 0.8,
    "xtick.color": TEXT_2,
    "ytick.color": TEXT_2,
    "xtick.major.size": 0,
    "ytick.major.size": 0,
    "figure.dpi": 100,
    "savefig.dpi": 160,
    "savefig.bbox": "tight",
    "savefig.facecolor": "white",
})


def brl(x, _=None):
    """R$ axis labels: 1.2M, 850k."""
    if abs(x) >= 1e6:
        return f"R${x / 1e6:.1f}M"
    if abs(x) >= 1e3:
        return f"R${x / 1e3:.0f}k"
    return f"R${x:.0f}"


def subtitle(ax, text):
    ax.text(0, 1.02, text, transform=ax.transAxes, color=TEXT_2, fontsize=9.5, va="bottom")


def save(fig, name):
    fig.savefig(OUT / name)
    plt.close(fig)
    print("saved", OUT / name)


# ---------------------------------------------------------------- Q1 ---------
def chart_monthly_revenue():
    df = pd.read_csv(RESULTS / "q1_monthly_performance.csv", parse_dates=["month"])
    peak = df["revenue"].idxmax()
    colors = [BLUE if i == peak else "#84b9f3" for i in df.index]

    fig, ax = plt.subplots(figsize=(10, 4.6))
    ax.bar(df["month"].dt.strftime("%b\n%y"), df["revenue"], color=colors, width=0.72)
    ax.yaxis.set_major_formatter(mtick.FuncFormatter(brl))
    ax.grid(axis="x", visible=False)
    yoy = pd.read_csv(RESULTS / "q1_yoy_summary.csv").set_index("year")["revenue"]
    ax.set_title(f"Revenue grew {yoy[2018] / yoy[2017]:.1f}x year over year, "
                 "with the single biggest month on Black Friday 2017", pad=26)
    subtitle(ax, "Revenue (items + freight) of delivered orders by purchase month. "
                 "Growth compares Jan–Aug 2018 with Jan–Aug 2017")
    p = df.loc[peak]
    ax.annotate(f"Nov 2017: {brl(p['revenue'])}\n(+{p['revenue_mom_pct']:.0f}% MoM)",
                xy=(peak - 0.36, p["revenue"] * 0.97), xytext=(peak - 4.6, p["revenue"] * 0.86),
                ha="center",
                color=TEXT, fontsize=9.5,
                arrowprops=dict(arrowstyle="-", color=TEXT_2, lw=0.8))
    ax.margins(x=0.01)
    save(fig, "q1_monthly_revenue.png")


# ---------------------------------------------------------------- Q2 ---------
def chart_category_pareto():
    df = pd.read_csv(RESULTS / "q2_category_revenue.csv")
    pareto = pd.read_csv(RESULTS / "q2_pareto_summary.csv").iloc[0]
    n80 = int(pareto["categories_to_reach_80pct"])
    top = df.head(n80).iloc[::-1]          # largest at the top
    fig, ax = plt.subplots(figsize=(9, 6.4))
    ax.barh(top["category"].str.replace("_", " "), top["revenue_share_pct"], color=BLUE, height=0.68)
    for y, (share, cum) in enumerate(zip(top["revenue_share_pct"], top["cumulative_share_pct"])):
        ax.text(share + 0.12, y, f"{share:.1f}%   (cum. {cum:.1f}%)", va="center", fontsize=8.5, color=TEXT_2)
    ax.xaxis.set_major_formatter(mtick.PercentFormatter(decimals=0))
    ax.set_xlim(0, top["revenue_share_pct"].max() * 1.45)
    ax.grid(axis="y", visible=False)
    ax.set_title(f"{n80} of {int(pareto['total_categories'])} categories bring in 80% of revenue", pad=26)
    subtitle(ax, f"Share of total revenue by product category; the top 10 alone = {pareto['top10_share_pct']:.0f}%")
    save(fig, "q2_category_pareto.png")


# ---------------------------------------------------------------- Q3 ---------
def chart_delay_vs_review():
    df = pd.read_csv(RESULTS / "q3_delay_buckets.csv").sort_values("bucket_order")
    late = df["delay_bucket"].str.contains("late")
    colors = [ORANGE if l else GRAY for l in late]
    fig, ax = plt.subplots(figsize=(9, 4.6))
    bars = ax.bar(df["delay_bucket"], df["avg_review_score"], color=colors, width=0.62)
    for b, score, low, n in zip(bars, df["avg_review_score"], df["pct_1_2_stars"], df["orders"]):
        ax.text(b.get_x() + b.get_width() / 2, score + 0.08, f"{score:.2f} ★",
                ha="center", fontsize=10.5, color=TEXT, fontweight="semibold")
        ax.text(b.get_x() + b.get_width() / 2, 0.15, f"{low:.0f}% gave\n1–2 stars\n\n{n:,} orders",
                ha="center", va="bottom", fontsize=8.5, color="white" if score > 1.4 else TEXT)
    ax.set_ylim(0, 5)
    ax.set_ylabel("Average review score (1–5)")
    ax.grid(axis="x", visible=False)
    ax.set_title("Each extra day late costs stars: 8+ days late averages 1.7 vs 4.3 when early", pad=26)
    subtitle(ax, "Average review score by delivery date vs. the estimated date shown at checkout")
    save(fig, "q3_delay_vs_review.png")


# ---------------------------------------------------------------- Q4 ---------
def chart_cohort_heatmap():
    df = pd.read_csv(RESULTS / "q4_cohort_retention.csv", parse_dates=["cohort_month"])
    summary = pd.read_csv(RESULTS / "q4_repeat_summary.csv").iloc[0]
    wide = (df[df["month_number"].between(1, 12)]
            .pivot(index="cohort_month", columns="month_number", values="retention_pct")
            .reindex(columns=range(1, 13)))
    sizes = df.groupby("cohort_month")["cohort_size"].max()
    wide = wide.reindex(sizes.index)
    # A missing cell means one of two things: nobody came back (a real 0%),
    # or the month is after the end of the data (Aug 2018) -> not observable.
    last = pd.Timestamp("2018-08-01")
    for cohort in wide.index:
        for m in wide.columns:
            observable = cohort + pd.DateOffset(months=m) <= last
            if observable and pd.isna(wide.loc[cohort, m]):
                wide.loc[cohort, m] = 0.0
            elif not observable:
                wide.loc[cohort, m] = float("nan")
    cmap = LinearSegmentedColormap.from_list("seq_blue", SEQ_BLUE)
    cmap.set_bad("#f5f5f3")

    fig, ax = plt.subplots(figsize=(10, 7))
    im = ax.imshow(wide.values, cmap=cmap, vmin=0, vmax=0.8, aspect="auto")
    ax.set_xticks(range(12), [str(m) for m in range(1, 13)])
    ax.set_yticks(range(len(wide)),
                  [f"{d:%b %Y}  (n={sizes[d]:,})" for d in wide.index], fontsize=8.5)
    ax.set_xlabel("Months after first purchase")
    ax.grid(False)
    for s in ax.spines.values():
        s.set_visible(False)
    for r in range(wide.shape[0]):
        for c in range(wide.shape[1]):
            v = wide.iat[r, c]
            if pd.notna(v):
                ax.text(c, r, f"{v:.2f}", ha="center", va="center", fontsize=7.5,
                        color="white" if v >= 0.45 else TEXT)
    cb = fig.colorbar(im, ax=ax, fraction=0.03, pad=0.02, format=mtick.PercentFormatter(decimals=1))
    cb.outline.set_visible(False)
    cb.ax.tick_params(colors=TEXT_2, labelsize=8)
    ax.set_title(f"Fewer than 1 in 100 customers come back in any later month "
                 f"(repeat rate {summary['repeat_rate_orders_pct']:.1f}%)", pad=26)
    subtitle(ax, "% of each first-purchase cohort that bought again N months later (gray = not observable yet)")
    save(fig, "q4_cohort_retention.png")


# ---------------------------------------------------------------- Q6 ---------
def chart_installments():
    df = pd.read_csv(RESULTS / "q6_installments.csv").sort_values("bucket_order")
    x = range(len(df))
    w = 0.38
    fig, ax = plt.subplots(figsize=(9, 4.6))
    b1 = ax.bar([i - w / 2 - 0.01 for i in x], df["aov"], width=w, color=BLUE, label="Average order value")
    b2 = ax.bar([i + w / 2 + 0.01 for i in x], df["median_order_value"], width=w, color=ORANGE,
                label="Median order value")
    for bars in (b1, b2):
        for b in bars:
            ax.text(b.get_x() + b.get_width() / 2, b.get_height() + 6, f"R${b.get_height():.0f}",
                    ha="center", fontsize=8.5, color=TEXT_2)
    ax.set_xticks(list(x), [f"{lbl}\n{s:.0f}% of card orders" for lbl, s in
                            zip(df["installments_bucket"], df["share_of_cc_orders_pct"])])
    ax.yaxis.set_major_formatter(mtick.FuncFormatter(brl))
    ax.set_xlabel("Number of credit-card installments")
    ax.grid(axis="x", visible=False)
    ax.legend(frameon=False, loc="upper left")
    corr = df["corr_installments_vs_value"].iloc[0]
    ax.set_title("Bigger baskets are paid in more installments: 10+ installments ≈ 4x the value of paid-in-full orders", pad=26)
    subtitle(ax, f"Credit-card orders only (75% of orders). Correlation installments vs. value r = {corr:.2f}")
    save(fig, "q6_installments_vs_value.png")


if __name__ == "__main__":
    chart_monthly_revenue()
    chart_category_pareto()
    chart_delay_vs_review()
    chart_cohort_heatmap()
    chart_installments()
