"""Figures for the v2 sensitivity test (output of sensitivity.sh).

Usage:  python v2_attenuation/plot_sensitivity.py <folder>/sensitivity_results.csv
Writes: sensitivity_k.png and sensitivity_alpha.png next to the CSV, and prints summary sentences.
"""
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import pandas as pd

csv = Path(sys.argv[1] if len(sys.argv) > 1 else "sensitivity_results.csv")
df = pd.read_csv(csv)
out = csv.parent
K_DEFAULT, A_DEFAULT = 0.01, 1.0
K_PLAUSIBLE = (0.001, 0.01)  # 0.03-0.3 m/km over fields (n ~ 0.03): most published attenuation rates
grid = df[df.water_level_shift_m == 0]
SCEN = list(dict.fromkeys(grid.scenario))  # scenarios run on the full k x alpha grid, in file order
COLORS = ["tab:blue", "tab:red", "tab:green", "tab:purple"]
shifted = df[df.water_level_shift_m != 0]

# ---------- 1. Flooded area and mean depth vs k (alpha = default) ----------
fig, axes = plt.subplots(1, 2, figsize=(10, 4))
for scen, color in zip(SCEN, COLORS):
    d = grid[(grid.scenario == scen) & (grid.alpha == A_DEFAULT)].sort_values("k")
    axes[0].plot(d.k, d.area_km2, "o-", color=color, label=scen)
    axes[1].plot(d.k, d.mean_depth_m, "o-", color=color, label=scen)
if len(shifted) >= 2:  # DTM uncertainty: water level -/+ 0.3 m at the default k and alpha
    lo, hi = shifted.area_km2.min(), shifted.area_km2.max()
    axes[0].fill_between([0, grid.k.max()], lo, hi, color="grey", alpha=0.15,
                         label=f"{shifted.scenario.iloc[0].rsplit('_', 1)[0]}, water level ± 0.3 m (DTM error)")
for ax, ylabel in zip(axes, ["Flooded area (km²)", "Mean flood depth (m)"]):
    ax.set_xscale("symlog", linthresh=0.001)  # symlog so that k = 0 (connected bathtub) is shown
    ax.axvspan(*K_PLAUSIBLE, color="gold", alpha=0.2, label="published rates (0.03–0.3 m/km over fields)")
    ax.axvline(K_DEFAULT, color="k", ls=":", lw=1)
    ax.set_xlabel("attenuation coefficient k (k = 0: no attenuation)")
    ax.set_ylabel(ylabel)
    ax.grid(alpha=0.3)
axes[0].legend(fontsize=7)
fig.suptitle(f"Sensitivity to k (α = {A_DEFAULT:g})")
fig.tight_layout()
fig.savefig(out / "sensitivity_k.png", dpi=200)

# ---------- 2. Flooded area vs alpha (k = default) ----------
fig, ax = plt.subplots(figsize=(5, 4))
for scen, color in zip(SCEN, COLORS):
    d = grid[(grid.scenario == scen) & (grid.k == K_DEFAULT)].sort_values("alpha")
    ax.plot(d.alpha, d.area_km2, "o-", color=color, label=scen)
ax.set_xlabel("slope weight α (α = 0: roughness only)")
ax.set_ylabel("Flooded area (km²)")
ax.set_title(f"Sensitivity to α (k = {K_DEFAULT:g})")
ax.grid(alpha=0.3)
ax.legend(fontsize=7)
fig.tight_layout()
fig.savefig(out / "sensitivity_alpha.png", dpi=200)

# ---------- 3. Summary sentences ----------
print(f"\nFlooded area over the published range of k (alpha = {A_DEFAULT:g}):")
for scen in SCEN:
    d = grid[(grid.scenario == scen) & (grid.alpha == A_DEFAULT)]
    r = d[d.k.between(*K_PLAUSIBLE)]
    ref = d[d.k == K_DEFAULT].area_km2.iloc[0]
    flat = d[d.k == 0].area_km2.iloc[0]
    print(f"  {scen}: {r.area_km2.min():.2f}-{r.area_km2.max():.2f} km² "
          f"(default k: {ref:.2f} km²; no attenuation: {flat:.2f} km²)")
print(f"\nEffect of alpha (k = {K_DEFAULT:g}), flooded area from alpha = {grid.alpha.min():g} to {grid.alpha.max():g}:")
for scen in SCEN:
    d = grid[(grid.scenario == scen) & (grid.k == K_DEFAULT)].sort_values("alpha")
    print(f"  {scen}: {d.area_km2.iloc[0]:.2f} -> {d.area_km2.iloc[-1]:.2f} km²")
if len(shifted) >= 2:
    print(f"\nDTM uncertainty (water level ± 0.3 m, default k and alpha): {lo:.2f}-{hi:.2f} km²")
print(f"\nFigures: {out / 'sensitivity_k.png'}, {out / 'sensitivity_alpha.png'}")
