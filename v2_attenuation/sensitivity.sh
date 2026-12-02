#!/usr/bin/env bash
# =====================================================================================
#  v2 sensitivity test: how much do the results depend on k and alpha?
#
#  k and alpha are not calibrated (no observed flood event for this coast), so this script
#  reruns the v2 attenuation for a grid of values and records, for each run:
#  flooded area, mean depth and the share of the flooded area deeper than 0.5 m.
#
#    k     = 0, 0.001, 0.002, 0.003, 0.005, 0.01, 0.03, 0.1   (k = 0: connected bathtub; 0.01: v2 default;
#            0.005: largest k keeping olive groves and forest within the Vafeidis et al. maxima)
#            0.001-0.01 = 0.03-0.3 m/km over fields (n ~ 0.03), the range of most published
#            attenuation rates (Vafeidis et al. 2019; Kasmalkar et al. 2024: 0.2 m/km)
#    alpha = 0, 1, 2, 5, 10                     (alpha = 0: roughness only)
#    + DTM uncertainty: default k and alpha with the water level shifted by -0.3 / +0.3 m
#      (the LiDAR DTM vertical accuracy; shifting the water level = shifting the terrain)
#
#  Scenarios: by default the 100-year extreme sea level, SSP5-8.5, 2020 and 2080 (weakest and
#  strongest forcing). Edit RUNS below to test others.
#
#  Before running: ESL_main.sh (it creates the sea-level rasters ESL_<TAG>_<SCEN>_<VAR>_<YEAR>).
#  r.cost is the slow step and does not depend on k, so it runs once per (scenario, alpha).
#
#  Usage, in the GRASS terminal of the mapset:
#    bash v2_attenuation/sensitivity.sh <output_folder>
#  Outputs: sensitivity_results.csv (+ sensitivity_sectors.csv if a 'sectors' raster exists)
#  Plot:    python v2_attenuation/plot_sensitivity.py <output_folder>/sensitivity_results.csv
# =====================================================================================
set -euo pipefail

OUTDIR=${1:-./sensitivity_v2}
mkdir -p "${OUTDIR}"
CSV="${OUTDIR}/sensitivity_results.csv"
SECTOR_CSV="${OUTDIR}/sensitivity_sectors.csv"

# --- GRASS map names: same layers as ESL_main.sh / MSL_main.sh (override with environment variables) ---
DTM=${DTM:-dtm}
ROUGHNESS=${ROUGHNESS:-roughness_papaio}
SHORELINE_RAST=${SHORELINE_RAST:-shoreline_rast}
LAND_MASK=${LAND_MASK:-landmask}            # vector
TAG=${TAG:-v2_tsl_corr36_7cm}

K_LIST=(0 0.001 0.002 0.003 0.005 0.01 0.03 0.1)
ALPHA_LIST=(0 1 2 5 10)
K_DEFAULT=0.01
ALPHA_DEFAULT=1.0
DEFAULT_N=0.05
DEPTH_CORR=1
DEEP=0.5
DTM_ERROR=0.3

# label | sea-level raster (from ESL_main.sh) | water-level shift (m) | grid or default
RUNS=(
  "SSP585_rl100_2020|ESL_${TAG}_SSP585_rl_100yr_2020|0|grid"
  "SSP585_rl100_2080|ESL_${TAG}_SSP585_rl_100yr_2080|0|grid"
  "SSP585_rl100_2080_minus03|ESL_${TAG}_SSP585_rl_100yr_2080|-${DTM_ERROR}|default"
  "SSP585_rl100_2080_plus03|ESL_${TAG}_SSP585_rl_100yr_2080|${DTM_ERROR}|default"
)

# ---------- helpers ----------
tag() { echo "$1" | tr '.' 'p' | tr '-' 'm'; }
stat() { r.univar -g map="$1" 2>/dev/null | grep "^$2=" | cut -d= -f2; }

if g.list type=raster pattern=MASK | grep -q MASK; then r.mask -r; fi
g.region raster=${DTM}
eval "$(g.region -g)"
RES=${ewres}                                                    # r.cost counts cells: x RES = metres
CELL_KM2=$(awk -v a="${nsres}" -v b="${ewres}" 'BEGIN{print a*b/1e6}')
HAS_SECTORS=$(g.list type=raster pattern=sectors | grep -c '^sectors$' || true)

for RUN in "${RUNS[@]}"; do
  IFS='|' read -r NAME WL_SRC SHIFT MODE <<< "${RUN}"
  if ! g.list type=raster pattern="${WL_SRC}" | grep -qx "${WL_SRC}"; then
    echo "Missing sea-level raster ${WL_SRC}: run ESL_main.sh first (or edit RUNS)." >&2
    exit 1
  fi
done

# ---------- static layers (as in ESL_main.sh) ----------
N_MAX=$(stat "${ROUGHNESS}" max)
if awk -v m="${N_MAX}" 'BEGIN{exit !(m > 1)}'; then
  r.mapcalc --overwrite --quiet "sens_n = ${ROUGHNESS} / 1000.0"
else
  r.mapcalc --overwrite --quiet "sens_n = ${ROUGHNESS}"
fi
r.slope.aspect --overwrite --quiet elevation=${DTM} slope=sens_slope_pct format=percent
r.mapcalc --overwrite --quiet "sens_slope = sens_slope_pct / 100.0"
if [[ "${DEPTH_CORR}" == "1" ]]; then
  r.mapcalc --overwrite --quiet "sens_dtm_c = if(${DTM} < 0, 0, ${DTM})"
else
  r.mapcalc --overwrite --quiet "sens_dtm_c = ${DTM}"
fi
r.grow --overwrite --quiet input=${SHORELINE_RAST} output=sens_shore_grown radius=1.5

echo "scenario,water_level_shift_m,k,alpha,area_km2,mean_depth_m,deep_share,cells" > "${CSV}"
[[ "${HAS_SECTORS}" == "1" ]] && echo "scenario,water_level_shift_m,k,alpha,sector,area_km2,mean_depth_m" > "${SECTOR_CSV}"

for RUN in "${RUNS[@]}"; do
  IFS='|' read -r NAME WL_SRC SHIFT MODE <<< "${RUN}"
  echo ">>> ${NAME} (${WL_SRC}, shift ${SHIFT} m, ${MODE})"

  # water level (with the optional shift), candidates and seeds
  r.mapcalc --overwrite --quiet "sens_wl = ${WL_SRC} + (${SHIFT})"
  r.mask --quiet vector=${LAND_MASK}
  r.mapcalc --overwrite --quiet "sens_cand = if(!isnull(${DTM}) && ${DTM} < sens_wl, 1, null())"
  r.mask --quiet -r
  r.mapcalc --overwrite --quiet "sens_seed = if(!isnull(sens_shore_grown) && !isnull(sens_cand), 1, null())"

  if [[ "${MODE}" == "grid" ]]; then ALPHAS=("${ALPHA_LIST[@]}"); KS=("${K_LIST[@]}"); else ALPHAS=("${ALPHA_DEFAULT}"); KS=("${K_DEFAULT}"); fi

  for ALPHA in "${ALPHAS[@]}"; do
    r.mapcalc --overwrite --quiet "sens_cost = if(!isnull(sens_cand), \
        if(isnull(sens_n), ${DEFAULT_N}, sens_n) * (1.0 + ${ALPHA} * if(isnull(sens_slope), 0.0, sens_slope)), null())"
    r.cost --overwrite --quiet -k input=sens_cost start_raster=sens_seed output=sens_fd

    for K in "${KS[@]}"; do
      r.mapcalc --overwrite --quiet "sens_depth = if(!isnull(sens_fd) && (sens_wl - ${K} * ${RES} * sens_fd) > ${DTM}, \
          (sens_wl - ${K} * ${RES} * sens_fd) - sens_dtm_c, null())"
      r.mapcalc --overwrite --quiet "sens_deep = if(sens_depth > ${DEEP}, 1, null())"
      CELLS=$(stat sens_depth n); CELLS=${CELLS:-0}
      MEAN=$(stat sens_depth mean); MEAN=${MEAN:-0}
      DEEPN=$(stat sens_deep n); DEEPN=${DEEPN:-0}
      awk -v s="${NAME}" -v sh="${SHIFT}" -v k="${K}" -v a="${ALPHA}" -v n="${CELLS}" -v m="${MEAN}" \
          -v d="${DEEPN}" -v c="${CELL_KM2}" \
          'BEGIN{printf "%s,%s,%s,%s,%.4f,%.4f,%.4f,%d\n", s, sh, k, a, n*c, m, (n>0 ? d/n : 0), n}' >> "${CSV}"
      if [[ "${HAS_SECTORS}" == "1" ]]; then
        # r.univar -t columns: zone,label,non_null_cells,null_cells,min,max,range,mean,...
        r.univar -t map=sens_depth zones=sectors separator=comma 2>/dev/null | tail -n +2 | \
          awk -F, -v s="${NAME}" -v sh="${SHIFT}" -v k="${K}" -v a="${ALPHA}" -v c="${CELL_KM2}" \
          '{printf "%s,%s,%s,%s,%s,%.4f,%.4f\n", s, sh, k, a, ($2 != "" ? $2 : $1), $3*c, $8}' >> "${SECTOR_CSV}"
      fi
      echo "    k=${K} alpha=${ALPHA}: ${CELLS} cells"
    done
  done
done

g.remove -f --quiet type=raster name="sens_n,sens_slope_pct,sens_slope,sens_dtm_c,sens_shore_grown,sens_wl,sens_cand,sens_seed,sens_cost,sens_fd,sens_depth,sens_deep"
echo "=============================================="
echo "Results: ${CSV}"
[[ "${HAS_SECTORS}" == "1" ]] && echo "Per sector: ${SECTOR_CSV}"
echo "Plot: python v2_attenuation/plot_sensitivity.py ${CSV}"
