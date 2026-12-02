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
| `K` | 0.01 | water level drops k·n m per m: 0.13 m/km on urban land, 0.30 on fields, 1.0 in forest |
| `ALPHA` | 1.0 | slope weight; 0 = roughness only |
| `DEFAULT_N` | 0.05 | Manning's n where the land-cover map has no value |
| `DEPTH_CORR` | 1 | 1 = terrain below 0 counted as 0 in the depth; 0 = off |

k is a default, not a calibrated value. For reference, published attenuation rates range from a few cm/km
to about 1 m/km (Vafeidis et al., 2019); Kasmalkar et al. (2024) found 0.2 m/km best against a hydrodynamic model.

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

Tested on a synthetic coast in GRASS 8.4: the flat (k = 0) result matches a connected bathtub, and the attenuated
area decreases with k as expected. The results for Lecce have not been produced with v2 yet.
