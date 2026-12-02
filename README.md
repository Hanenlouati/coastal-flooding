# Coastal Flooding under Sea-Level Rise: Lecce, Italy (2020–2080)

Where and how deep will the Lecce coastline (Apulia, Italy) flood as sea level rises? This project maps **flood extent and flood depth on a 1 m terrain model** for two climate scenarios and four time horizons, for both:

- **Mean sea level (MSL)**: the permanent rise of the everyday water level, and
- **Extreme sea level (ESL)**: storm-surge and wave events, here the **100-year return level** (also 10- and 50-year),

each **with and without vertical land movement (VLM)**, i.e. whether the coast is slowly sinking.

**Modelling in GRASS GIS** (bash workflow) · **maps and statistics in Python** (rasterio, geopandas, matplotlib).
Work carried out at **CMCC** (Euro-Mediterranean Center on Climate Change).

![ESL 100-year flood depth, SSP5-8.5, with VLM, 2020 to 2080](docs/esl_vlm_rl100_ssp585_2020-2080.jpg)
*100-year extreme sea level, high-emission scenario (SSP5-8.5), with vertical land movement: 2020 · 2040 / 2060 · 2080. Darker blue = deeper water. Hot spots: the Idume area and the Acquatina lagoon.*

## Key results

Flooded area on land (cost-damped depth, 1 m grid), computed from the final GeoTIFFs:

**Extreme sea level, 100-year return level**

| Scenario | VLM | 2020 | 2040 | 2060 | 2080 | Change 2020→2080 |
|---|---|---|---|---|---|---|
| SSP2-4.5 | with | 3.70 km² | 3.89 km² | 4.21 km² | **4.53 km²** | +22% |
| SSP2-4.5 | without | 3.70 km² | 3.71 km² | 3.98 km² | 4.21 km² | +14% |
| SSP5-8.5 | with | 3.63 km² | 3.90 km² | 4.17 km² | **4.39 km²** | +21% |
| SSP5-8.5 | without | 3.65 km² | 3.73 km² | 3.94 km² | 4.09 km² | +12% |

Mean flood depth ≈ 0.36–0.41 m, maximum ≈ 1.6–1.8 m; flood volume grows from ≈ 1.3 to ≈ 1.8 million m³.

**Mean sea level (permanent flooding)**

| Scenario | VLM | 2020 | 2040 | 2060 | 2080 |
|---|---|---|---|---|---|
| SSP2-4.5 | with | 0.13 km² | 0.17 km² | 0.17 km² | **0.27 km²** |
| SSP2-4.5 | without | 0.02 km² | 0.03 km² | 0.02 km² | 0.03 km² |
| SSP5-8.5 | with | 0.15 km² | 0.15 km² | 0.21 km² | **0.27 km²** |
| SSP5-8.5 | without | 0.02 km² | 0.02 km² | 0.03 km² | 0.03 km² |

**Takeaways**
- **Storms are the main threat.** A 100-year event floods **~3.7 km² already today**, and **4.4–4.5 km² by 2080**, more than 15× the area lost permanently to mean sea-level rise.
- **Land subsidence matters as much as the ocean.** Including vertical land movement multiplies the permanently flooded area by **5–10×** (0.03 → 0.27 km² in 2080) and roughly **doubles the growth** of storm flooding (+12–14% → +21–22%).
- **Hot spots:** the Idume area and the **Acquatina lagoon**, where low-lying land connects directly to the sea.
- The two scenarios stay close until 2080: emission pathways diverge mostly after mid-century, and these projections stop at 2080.

## Maps

All panels show 2020 · 2040 (top) and 2060 · 2080 (bottom), flood depth on top of OpenStreetMap.

<details open><summary><b>Extreme sea level (100-year), SSP2-4.5, with VLM</b></summary>

![](docs/esl_vlm_rl100_ssp245_2020-2080.jpg)
</details>

<details><summary><b>Extreme sea level (100-year), without VLM (SSP2-4.5 and SSP5-8.5)</b></summary>

![](docs/esl_novlm_rl100_ssp245_2020-2080.jpg)
![](docs/esl_novlm_rl100_ssp585_2020-2080.jpg)
</details>

<details><summary><b>Mean sea level, with VLM (SSP2-4.5 and SSP5-8.5)</b></summary>

Flooding is limited to a thin strip along the shoreline and the lagoon edges, so it is hard to see at this scale; see the table above.

![](docs/msl_vlm_ssp245_2020-2080.jpg)
![](docs/msl_vlm_ssp585_2020-2080.jpg)
</details>

<details><summary><b>Mean sea level, without VLM (SSP2-4.5 and SSP5-8.5)</b></summary>

![](docs/msl_novlm_ssp245_2020-2080.jpg)
![](docs/msl_novlm_ssp585_2020-2080.jpg)
</details>

## Method

A plain "bathtub" model floods every cell lower than the sea, even inland depressions that the water cannot reach. This workflow adds **hydraulic connectivity** and **friction**:

1. **Water level surface:** projected sea-level points (`.gpkg`) are rasterised (`v.to.rast`) and spread inland with the nearest coastal value (`r.grow.distance`).
2. **Candidate cells:** land where terrain elevation < water level, inside the land mask (`r.mapcalc`, `r.mask`).
3. **Friction:** slope (normalised by its 95th percentile, `r.slope.aspect`) × land-cover roughness (Manning-type coefficients from Copernicus Coastal Zones 2018).
4. **Connectivity:** least-cost distance from the shoreline through the friction surface (`r.cost`). Only cells reachable from the sea can flood.
5. **Depth:**
   - raw depth = water level − terrain elevation
   - **cost-damped depth** = raw depth × (1 − cost / P95(cost)): water loses height as it travels across rough or steep terrain. This is the depth shown in the maps and tables.
6. **Export:** GeoTIFFs per scenario, return level and year (`r.out.gdal`), then maps and zooms (Idume, Frigole) with Python.

| Setting | Values |
|---|---|
| Scenarios | SSP2-4.5 (intermediate), SSP5-8.5 (high emissions) |
| Years | 2020, 2040, 2060, 2080 |
| Water levels | MSL; ESL return levels 10, 50 and 100 years |
| Vertical correction | +36.7 cm datum correction (`corr36_7cm`); with / without VLM |
| Terrain | 1 m DTM, RDN2008 / UTM 33N (EPSG:7792) |
| Area | Lecce coast: Torre Rinalda, Idume, Torre Chianca, Acquatina, Frigole |

## Versions

- **v1** (`ESL/`, `MSL/`): the workflow and results above. Depth reduced by the normalised cost, depth × (1 − cost / P95(cost)).
- **v2** ([`v2_attenuation/`](v2_attenuation/)): absolute attenuation, water level = sea level − k × Manning-weighted friction distance, so the attenuation no longer depends on the size of the flooded area. Formulation developed within the CMCC coastal-flood team (manuscript in preparation). Lecce results and sensitivity test in the [v2 README](v2_attenuation/README.md#results-for-lecce-extreme-sea-level).

## Repository

```
├── ESL/
│   ├── main.sh   # GRASS GIS workflow: extreme sea level (10/50/100-year), all scenarios and years
│   └── plot.py   # Python maps: full coast + zooms (Idume, Frigole)
├── MSL/
│   ├── main.sh   # GRASS GIS workflow: mean sea level
│   └── plot.py   # Python maps
├── v2_attenuation/  # v2: absolute water-level attenuation (see its README)
└── docs/         # result panels used in this README
```

## How to run

**1. Flood modelling (GRASS GIS 8+).** Import the inputs into a mapset (`dtm`, `roughness_papaio`, `shoreline_rast`, `landmask`), set `TAG`, `BASE_DIR` (water-level points) and `EXPORT_DIR` at the top of the script, then in the GRASS terminal:

```bash
g.mapset mapset=<your_mapset>
bash ESL/main.sh      # or MSL/main.sh
```

**2. Maps (Python 3.9+).**

```bash
pip install numpy matplotlib rasterio geopandas pyproj
python ESL/plot.py    # set TAG, FLOOD_DIR, OSM_BACKGROUND and LECCE_ROADS at the top
```

Outputs per run: `*_flood_depth.tif` (raw depth), `*_advanced_depth_cost.tif` (cost-damped, P95-normalised) and `*_advanced_depth_max.tif` (cost-damped, max-normalised), plus PNG maps.

## Data sources

- **Sea-level projections:** AdriaClimPlus: mean total sea level from the NEMO ocean model, extreme total sea level combining NEMO and the WW3 wave model.
- **Roughness:** Copernicus Land Monitoring Service, Coastal Zones 2018.
- **Terrain:** 1 m DTM, Municipality of Lecce.
- **Background:** © OpenStreetMap contributors.

The input data are not redistributed in this repository.
