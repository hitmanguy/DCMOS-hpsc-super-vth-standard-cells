#!/usr/bin/env python3
"""autosim_plot.py waves.txt out.png "A,B,Z" title  -- stacked digital-style plot of ocnPrint output."""
import sys, re
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt

src, png, names, title = sys.argv[1], sys.argv[2], sys.argv[3].split(","), sys.argv[4]
num = re.compile(r"^[-+]?\d")
rows = []
for line in open(src):
    f = line.split()
    if f and num.match(f[0]):
        try: rows.append([float(x) for x in f])
        except ValueError: pass
t = [r[0] * 1e9 for r in rows]
cols = [[r[i + 1] for r in rows] for i in range(len(names))]

fig, axes = plt.subplots(len(names), 1, sharex=True, figsize=(9, 1.3 * len(names) + 0.8))
if len(names) == 1: axes = [axes]
for ax, nm, y in zip(axes, names, cols):
    ax.plot(t, y, lw=1.4)
    ax.set_ylabel(nm, rotation=0, ha="right", va="center", fontsize=11)
    ax.grid(alpha=0.3); ax.set_ylim(-0.1, max(max(y), 1.0) * 1.1)
axes[-1].set_xlabel("time (ns)")
axes[0].set_title(f"{title} transient (autosim)")
fig.tight_layout(); fig.savefig(png, dpi=130)
