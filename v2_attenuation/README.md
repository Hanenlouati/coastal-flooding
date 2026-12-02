# v2: absolute water-level attenuation

Second version of the flood workflow. Same inputs, sea-level scenarios and outputs as v1 (`../ESL`, `../MSL`):
spatially varying sea level along the coast, extreme sea levels (10, 50, 100-year) and mean sea level,
SSP2-4.5 and SSP5-8.5, 2020–2080. Only the friction and attenuation step changes.

Formulation developed within the CMCC coastal-flood team (manuscript in preparation).

## What changes from v1

| Step | v1 | v2 |
|---|---|---|
| Roughness | Manning's n rescaled to 0–1 (min–max) | Manning's n used directly (0.013 urban … 0.10 forest) |
| Slope | degrees / 95th percentile, capped at 1 | grade = tan(slope), no rescaling |
| Cost per cell | slope × roughness | n × (1 + α·S) |
| Depth reduction | depth × (1 − cost / P95(cost)) | water level = sea level − k × friction distance |

Why: in v1 the attenuation is relative. A cell at the 95th percentile of the cost always loses all its depth,
so the same place is attenuated differently when the flooded area grows (e.g. 2020 vs 2080), and the product
slope × roughness gives zero cost on flat or smooth ground. In v2 the attenuation is absolute: the water
surface drops by k·n metres per metre travelled, so it can be compared with published attenuation rates.

## Equations

```
candidate  = land cell with z < WL0                    WL0: sea level (raster, varies along the coast)
cost       = n · (1 + α · S)                            n: Manning's n, S: slope grade
D_f        = least-cost path from the shoreline through the candidates (r.cost, × cell size → metres)
WL         = WL0 − k · D_f
depth      = WL − max(z, 0)   where WL > z              (depth correction for lagoon bottoms below 0)
```

Parameters (top of each script):

| Parameter | Default | Meaning |
|---|---|---|
| `K` | 0.005 | water level drops k·n m per m: 0.07 m/km on urban land, 0.15 on fields, 0.5 in forest (chosen after the sensitivity test, see below; override with `K=0.01 bash ...`) |
| `ALPHA` | 1.0 | slope weight; 0 = roughness only |
| `DEFAULT_N` | 0.05 | Manning's n where the land-cover map has no value |
| `DEPTH_CORR` | 1 | 1 = terrain below 0 counted as 0 in the depth; 0 = off |

k is not calibrated (no observed flood for this coast). k = 0.005 was chosen after the sensitivity test: it is the
largest value that keeps every land-use class within the maximum attenuation rates of Vafeidis et al. (2019, Table 2),
and it gives 0.15 m/km over fields, close to the 0.2 m/km that Kasmalkar et al. (2024) found best against a
hydrodynamic model.

## Outputs

Per scenario, return level and year: `FULL_<base>_flood_depth.tif` (connected bathtub, flat water surface, k = 0)
and `FULL_<base>_attenuated_depth.tif` (v2 result). Run tag `v2_tsl_corr36_7cm`, so v1 results are never overwritten.

## Run

In the GRASS terminal of the mapset (same layers as v1: `dtm`, `roughness_papaio`, `shoreline_rast`, `landmask`):

```bash
bash v2_attenuation/ESL_main.sh
bash v2_attenuation/MSL_main.sh
python v2_attenuation/ESL_plot.py
python v2_attenuation/MSL_plot.py
```

## Sensitivity test (k and α)

k and α are not calibrated, so `sensitivity.sh` reruns the attenuation for a grid of values and records the
flooded area, the mean depth and the share deeper than 0.5 m:

- k = 0, 0.001, 0.002, 0.003, 0.005, 0.01, 0.03, 0.1 (k = 0: no attenuation) × α = 0, 1, 2, 5, 10
- default scenarios: 100-year extreme sea level, SSP5-8.5, 2020 and 2080 (edit `RUNS` for others)
- DTM uncertainty: default k and α with the water level shifted by ± 0.3 m (the LiDAR vertical accuracy)
- per-sector results if a `sectors` raster exists in the mapset

r.cost does not depend on k, so it runs once per scenario and α (10 r.cost runs for 82 results).
Run it after `ESL_main.sh`, which creates the sea-level rasters:

```bash
bash v2_attenuation/sensitivity.sh sensitivity_v2
python v2_attenuation/plot_sensitivity.py sensitivity_v2/sensitivity_results.csv
```

Outputs: `sensitivity_results.csv`, `sensitivity_k.png` (area and depth vs k, with the range of published
rates and the DTM-error band) and `sensitivity_alpha.png`, plus summary lines such as
"flooded area over the published range of k: X–Y km²".

Tested on a synthetic coast in GRASS 8.4: the flat (k = 0) result matches a connected bathtub, the attenuated
area decreases with k as expected, and on Lecce the sensitivity script reproduces the main script exactly (k = 0.005 and 0.01).

## Results for Lecce (extreme sea level)

All 24 ESL scenarios, k = 0.005 (chosen after the sensitivity test below), α = 1, datum correction +0.367 m
(same sea-level inputs as v1).
The v2 flat result matches the v1 connected bathtub within 0.01 km² in every scenario, so the
differences below come only from the attenuation step.

Flooded area (km²) and mean depth (m), 100-year return level:

| Scenario | Year | No attenuation | v1 (relative, P95) | **v2 (k = 0.005)** | v2 (k = 0.01) |
|---|---|---|---|---|---|
| SSP2-4.5 | 2020 | 3.89 · 0.48 m | 3.70 · 0.37 m | **3.49 · 0.44 m** | 3.10 · 0.42 m |
| SSP2-4.5 | 2080 | 4.43 · 0.52 m | 4.21 · 0.40 m | **4.09 · 0.48 m** | 3.68 · 0.46 m |
| SSP5-8.5 | 2020 | 3.84 · 0.47 m | 3.65 · 0.35 m | **3.42 · 0.44 m** | 3.03 · 0.41 m |
| SSP5-8.5 | 2080 | 4.31 · 0.51 m | 4.09 · 0.38 m | **3.93 · 0.47 m** | 3.50 · 0.45 m |

v1 removes about 5% of the area but mostly makes the water shallower. v2 with k = 0.005 removes about 6–12%
of the area over all 24 scenarios (the cells far from the shore along rough paths) and keeps the depth close to
the bathtub; k = 0.01 would remove 16–21%.

### Sensitivity (SSP5-8.5, 100-year, α = 1)

| k | 0 | 0.001 | 0.002 | 0.003 | 0.005 | 0.01 | 0.03 | 0.1 |
|---|---|---|---|---|---|---|---|---|
| 2020 area (km²) | 3.84 | 3.76 | 3.68 | 3.60 | 3.42 | 3.03 | 1.93 | 0.81 |
| 2080 area (km²) | 4.31 | 4.24 | 4.17 | 4.10 | 3.93 | 3.50 | 2.37 | 1.01 |

![Sensitivity to k](figures/sensitivity_k.png)

- Over the published range (k = 0.001–0.01) attenuation removes 2–21% of the flooded area.
  k = 0.005 is the largest value that keeps every land-use class within the maximum rates of
  Vafeidis et al. (2019, Table 2); k = 0.01 exceeds them for olive groves and forest.
- α matters little: from 0 to 10 the area changes by about 0.2 km² (k = 0.01), so α = 1 is kept.
- The water level matters most: shifting it by ± 0.3 m (the DTM vertical accuracy) moves the
  2080 area from 1.74 to 5.18 km² (computed at k = 0.01), far more than any plausible change of k. The vertical datum
  correction is therefore the most important input to report.
