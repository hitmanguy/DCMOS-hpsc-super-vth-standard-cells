#!/usr/bin/env python3
"""Generate publication-grade benchmark figures for HPSC Super-Vth standard cells.

All numerical values match the verified Spectre simulation tables reported in
``docs/HPSC_Standard_Cells_DCMOS.pptx`` (Slides 9 and 12) and the reference
IEEE TCAD 2026 paper (Yadav, Oude Alink, Kokkeler, vol. 45, no. 3, Mar 2026).
"""

from __future__ import annotations

import argparse
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

REPO_ROOT = Path(__file__).resolve().parent.parent
FIGURES_DIR = REPO_ROOT / "docs" / "figures"

# Slide 9: Pre-layout GPDK 45 nm HVT (TT, 1.0 V, 25 C) vs stock gsclib045 HVT X1
# and reference IEEE TCAD 65 nm LP TT post-layout simulation.
CELLS = ["XOR2", "XNR2", "XOR3", "XNR3", "HA", "FA", "MAC1", "MAC2"]

OURS_FREQ_PCT = [13.7, 14.2, 6.5, 6.6, 6.4, 15.6, 13.6, -6.1]
PAPER_FREQ_PCT = [23.3, 21.2, 6.2, -1.1, 4.9, 40.0, 11.9, 13.7]

OURS_EDP_PCT = [-11.1, -12.4, -16.7, -17.0, -5.5, 18.9, -16.1, 54.7]
PAPER_EDP_PCT = [-27.9, -24.3, -21.6, -13.0, -14.9, -40.6, -25.0, -37.1]

# Slide 12: Multi-bit structural MAC arrays (schematic SVT, TT, 1.0 V, 25 C)
MAC_CONFIGS = ["8x8/24", "16x8/32", "16x16/40", "32x32/72"]
LEAK_P_NW = [12.76, 23.94, 42.08, 156.60]
LEAK_C_NW = [12.62, 24.59, 43.92, 168.25]
DELAY_P_NS = [0.746, 0.904, 1.520, 3.001]
DELAY_C_NS = [0.689, 0.866, 1.357, 2.613]
ENERGY_P_FJ = [172.6, 335.9, 621.2, 2662.5]
ENERGY_C_FJ = [133.9, 272.8, 460.0, 1991.2]


def print_summary() -> None:
    improved_edp = sum(1 for v in OURS_EDP_PCT if v < 0)
    faster_freq = sum(1 for v in OURS_FREQ_PCT if v > 0)
    print(f"Cell-level summary (n={len(CELLS)} cells): {faster_freq}/8 faster, {improved_edp}/8 lower EDP")
    for c, of, pf, oe, pe in zip(CELLS, OURS_FREQ_PCT, PAPER_FREQ_PCT, OURS_EDP_PCT, PAPER_EDP_PCT):
        print(f"  {c:<5s}: ours_freq={of:+5.1f}% (paper {pf:+5.1f}%) | ours_edp={oe:+5.1f}% (paper {pe:+5.1f}%)")
    print("\nMulti-bit MAC array deltas (Proposed vs. Commercial):")
    for cfg, lp, lc, dp, dc, ep, ec in zip(
        MAC_CONFIGS, LEAK_P_NW, LEAK_C_NW, DELAY_P_NS, DELAY_C_NS, ENERGY_P_FJ, ENERGY_C_FJ
    ):
        dl = (lp / lc - 1.0) * 100.0
        dd = (dp / dc - 1.0) * 100.0
        de = (ep / ec - 1.0) * 100.0
        print(f"  {cfg:<8s}: leak={dl:+5.1f}% | avg_delay={dd:+5.1f}% | energy={de:+5.1f}%")


def generate_figures(out_dir: Path = FIGURES_DIR) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    plt.rcParams.update({
        "figure.facecolor": "white",
        "axes.facecolor": "#F8FAFC",
        "axes.edgecolor": "#CBD5E1",
        "axes.grid": True,
        "grid.color": "#E2E8F0",
        "grid.linewidth": 0.7,
        "font.size": 9.5,
    })

    # Figure 1: Cell-level Frequency & EDP Comparison
    x = np.arange(len(CELLS))
    w = 0.37

    fig, axes = plt.subplots(1, 2, figsize=(13.2, 4.9))

    ax = axes[0]
    b1 = ax.bar(x - w / 2, OURS_FREQ_PCT, w, label="Ours (GPDK45 HVT Pre-Layout)", color="#0F766E", edgecolor="#1E293B", linewidth=0.5)
    b2 = ax.bar(x + w / 2, PAPER_FREQ_PCT, w, label="IEEE TCAD 2026 (65 nm LP TT)", color="#1D4ED8", alpha=0.82, edgecolor="#1E293B", linewidth=0.5)
    ax.axhline(0, color="#334155", linewidth=0.9)
    for bar, val in zip(b1, OURS_FREQ_PCT):
        off = 1.0 if val >= 0 else -1.2
        va = "bottom" if val >= 0 else "top"
        ax.text(bar.get_x() + bar.get_width() / 2, val + off, f"{val:+.1f}%", ha="center", va=va, fontsize=6.7, fontweight="bold", color="#0F766E" if val > 0 else "#B45309")
    ax.set_xticks(x)
    ax.set_xticklabels(CELLS, fontweight="bold")
    ax.set_ylim(-14, 48)
    ax.set_ylabel("Frequency Change vs. Baseline (%)")
    ax.set_title("A. Frequency Improvement (+ is faster)", fontsize=10.5, fontweight="bold", loc="left")
    ax.legend(loc="upper left", frameon=True, facecolor="white", edgecolor="#CBD5E1", fontsize=8.3)
    ax.grid(axis="x", visible=False)

    ax = axes[1]
    b1 = ax.bar(x - w / 2, OURS_EDP_PCT, w, label="Ours (GPDK45 HVT Pre-Layout)", color="#0F766E", edgecolor="#1E293B", linewidth=0.5)
    b2 = ax.bar(x + w / 2, PAPER_EDP_PCT, w, label="IEEE TCAD 2026 (65 nm LP TT)", color="#1D4ED8", alpha=0.82, edgecolor="#1E293B", linewidth=0.5)
    ax.axhline(0, color="#334155", linewidth=0.9)
    for bar, val in zip(b1, OURS_EDP_PCT):
        off = -1.6 if val <= 0 else 1.6
        va = "top" if val <= 0 else "bottom"
        ax.text(bar.get_x() + bar.get_width() / 2, val + off, f"{val:+.1f}%", ha="center", va=va, fontsize=6.7, fontweight="bold", color="#0F766E" if val < 0 else "#B45309")
    ax.set_xticks(x)
    ax.set_xticklabels(CELLS, fontweight="bold")
    ax.set_ylim(-50, 66)
    ax.set_ylabel("EDP Change vs. Baseline (%)")
    ax.set_title("B. Energy-Delay Product (- is better)", fontsize=10.5, fontweight="bold", loc="left")
    ax.legend(loc="upper left", frameon=True, facecolor="white", edgecolor="#CBD5E1", fontsize=8.3)
    ax.grid(axis="x", visible=False)

    fig.suptitle("Cell-Level Benchmark: HPSC Super-Vth Cells vs. Commercial Standard Cells (TT, 1.0 V, 25 C)", fontsize=12.5, fontweight="bold", y=1.01)
    fig.tight_layout()
    p1 = out_dir / "cell_level_edp_comparison.png"
    fig.savefig(p1, dpi=200, bbox_inches="tight", facecolor="white")
    plt.close(fig)

    # Figure 2: Multi-bit Structural MAC Array Scaling (Slide 12)
    xm = np.arange(len(MAC_CONFIGS))
    wm = 0.36
    fig, axes = plt.subplots(1, 3, figsize=(14.2, 4.7))

    panels = [
        ("A. Static Leakage (nW)", LEAK_P_NW, LEAK_C_NW, "Leakage Power (nW)", "nW"),
        ("B. Average Delay (ns)", DELAY_P_NS, DELAY_C_NS, "Average Delay (ns)", "ns"),
        ("C. Energy / Cycle (fJ)", ENERGY_P_FJ, ENERGY_C_FJ, "Energy per Cycle (fJ)", "fJ"),
    ]
    for ax, (title, p_vals, c_vals, ylabel, _unit) in zip(axes, panels):
        bp = ax.bar(xm - wm / 2, p_vals, wm, label="Proposed (HPSC)", color="#0F766E", edgecolor="#1E293B", linewidth=0.5)
        bc = ax.bar(xm + wm / 2, c_vals, wm, label="Commercial (gsclib045)", color="#64748B", alpha=0.85, edgecolor="#1E293B", linewidth=0.5)
        ymax = max(max(p_vals), max(c_vals))
        for bar, pv, cv in zip(bp, p_vals, c_vals):
            delta = (pv / cv - 1.0) * 100.0
            ax.text(
                bar.get_x() + bar.get_width() / 2,
                pv + ymax * 0.025,
                f"{delta:+.1f}%",
                ha="center",
                va="bottom",
                fontsize=7.7,
                fontweight="bold",
                color="#0F766E" if delta < 0 else "#B45309",
            )
        ax.set_xticks(xm)
        ax.set_xticklabels(MAC_CONFIGS, fontweight="bold")
        ax.set_ylim(0, ymax * 1.24)
        ax.set_ylabel(ylabel)
        ax.set_title(title, fontsize=10.5, fontweight="bold", loc="left")
        ax.grid(axis="x", visible=False)
        if ax is axes[0]:
            ax.legend(loc="upper left", frameon=True, facecolor="white", edgecolor="#CBD5E1", fontsize=8.3)

    fig.suptitle("Multi-Bit Structural MAC Arrays: Schematic-Level SVT Comparison (TT, 1.0 V, 25 C; Negative % = Better)", fontsize=12.5, fontweight="bold", y=1.01)
    fig.tight_layout()
    p2 = out_dir / "mac_array_scaling.png"
    fig.savefig(p2, dpi=200, bbox_inches="tight", facecolor="white")
    plt.close(fig)
    print(f"\nSaved:\n  - {p1}\n  - {p2}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Plot HPSC Super-Vth benchmark figures.")
    parser.add_argument("--no-plots", action="store_true", help="Skip writing PNG files.")
    args = parser.parse_args()
    print_summary()
    if not args.no_plots:
        generate_figures()


if __name__ == "__main__":
    main()
