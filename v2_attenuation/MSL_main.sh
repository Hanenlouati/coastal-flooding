#!/usr/bin/env bash
# =========================================================
#  Automated Flood Modeling Workflow (Mean Sea Level)
#  Based on r.cost with MSL anomaly data
#  Variant: +36.7 cm vertical correction dataset
# =========================================================

set -euo pipefail
if [[ -z "${GISBASE:-}" ]]; then
    echo "This script must run inside GRASS GIS (GRASS terminal, or: grass <mapset_path> --exec bash $0)." >&2
    exit 1
fi

# --- v2 attenuation parameters ---
K=${K:-0.005}     # attenuation coefficient (chosen after the sensitivity test): water level drops K*n m per m (0.07 m/km urban, 0.15 fields, 0.5 forest)
ALPHA=1.0         # slope weight in the cost n*(1+ALPHA*S); 0 = roughness only
DEFAULT_N=0.05    # Manning's n where the land-cover map has no value
DEPTH_CORR=1      # 1 = sub-datum terrain counted as 0 in the depth (lagoons); 0 = off

# -------------------------------
# USER CONFIGURATION
# the files below will be put inside a new mapset created in grass gis interface
# in grass gis terminal we switch to our mapset using this command: g.mapset mapset=#mapset_name ,
# then we run the script
# -------------------------------

# --- GRASS map names (NOT filesystem paths) ---
# These must already exist as raster/vector layers inside the active GRASS mapset
# (imported beforehand via r.import / v.import). Change these if your mapset uses
# different layer names. Same layers as used in main_esl.sh.
DTM="dtm"                       # GRASS raster: digital terrain model
ROUGHNESS="roughness_papaio"     # GRASS raster: land-cover roughness layer
SHORELINE_RAST="shoreline_rast"  # GRASS raster: shoreline start points for r.cost
LAND_MASK="landmask"             # GRASS vector: land boundary used for masking


TAG="v2_tsl_corr36_7cm"  # short label identifying this VLM/TSL correction + DTM version; used to tag output map names and the export folder

# --- Filesystem output path ---
# Root folder (on external drive) where all GeoTIFF exports for this MSL run are written.
# Update this if running on a different machine or drive.
EXPORT_DIR="${EXPORT_DIR:-/Volumes/WD/MSL_${TAG}}"   # override: EXPORT_DIR=/some/folder bash ...

mkdir -p "${EXPORT_DIR}"


# -------------------------------
# SET COMPUTATIONAL REGION
# -------------------------------

# Remove existing mask if any
if g.list type=raster pattern=MASK | grep -q MASK; then
    r.mask -r
fi
####################################

TARGET_YEARS=(2020 2040 2060 2080)


SCENARIOS=( "SSP245" "SSP585")

# --- Filesystem input path ---
# Root folder containing the source MSL/TSL point files (.gpkg), organized as:
#   <BASE_DIR>/projection<scenario>/tsl/tsl_<year>.gpkg
# Update this path if the data has been moved or you're running on another machine/user account.
# NOTE: different folder from the ESL workflow's BASE_DIR (this one ends in
# reprojected_7792_tsl_36_7_cm, without "esl").
BASE_DIR="/Users/hlouati/Library/CloudStorage/Dropbox-CMCC/hanen louati/shoreline_evolution/water_levels/reprojected_7792_tsl_36_7_cm"

# Set region to match DTM
g.region raster=${DTM}

# ========================================
# STEP 1: IMPORT AND RASTERIZE MSL DATA
# ========================================

for SCEN in "${SCENARIOS[@]}"; do
    SCEN_LOWER=$(echo "$SCEN" | tr '[:upper:]' '[:lower:]')

    for YEAR in "${TARGET_YEARS[@]}"; do

        # --- Constructed input file path ---
        # Points to the specific .gpkg file for this scenario/year combo, built from BASE_DIR above.
        GPKG="${BASE_DIR}/projection${SCEN_LOWER}/tsl/tsl_${YEAR}.gpkg"
        NAME="msl_pts_${TAG}_${SCEN}_${YEAR}"

        # Check if file exists before importing
        if [ ! -f "${GPKG}" ]; then
            echo "⚠️  File not found, skipping: ${GPKG}"
            continue
        fi

        echo ">>> Importing: ${GPKG}"

        # Import vector points
        v.import --overwrite input="${GPKG}" \
            output="${NAME}" \
            layer=msl_points

        g.region vector="${NAME}"

        # Rasterize using value column
        v.to.rast input="${NAME}" \
            output="${NAME}_rast" \
            use=attr \
            attribute_column=value \
            --overwrite

        # Propagate nearest coastal point value to every cell
        r.grow.distance input="${NAME}_rast" \
            value="MSL_${TAG}_${SCEN}_${YEAR}" \
            --overwrite

        echo ">>> MSL raster ready: MSL_${TAG}_${SCEN}_${YEAR}"

    done
done


# =====================================================================================
#  v2 ATTENUATION (absolute water-level attenuation)
#
#    candidate  = land cell with z < WL0              (WL0 = sea level raster, varies along the coast)
#    cost       = n * (1 + ALPHA * S)                 (n = Manning, S = slope grade = tan(slope))
#    D_f        = r.cost from the shoreline through the candidates  (sum of n*(1+ALPHA*S) * metres)
#    WL         = WL0 - K * D_f                       (water level drops K*n metres per metre)
#    depth      = WL - z_c   where WL > z             (z_c = max(z, 0) if DEPTH_CORR=1)
#
#  Compared with v1 (../ESL, ../MSL): no normalisation by P95 or max, so the attenuation does not
#  depend on the size of the flooded area, and flat or urban cells never have zero cost.
# =====================================================================================
attenuated_flood() {
    local WL0="$1" BASE="$2" OUTDIR="$3"
    local PREFIX="FULL_${BASE}"

    # 1. candidates: land cells below the water level
    r.mask --quiet vector=${LAND_MASK}
    r.mapcalc --overwrite --quiet "${BASE}_cand = if(!isnull(${DTM}) && ${DTM} < ${WL0}, 1, null())"
    r.mask --quiet -r

    # 2. seeds: shoreline cells (grown by one cell) that are candidates
    r.mapcalc --overwrite --quiet "${BASE}_seed = if(!isnull(v2_shore_grown) && !isnull(${BASE}_cand), 1, null())"

    # 3. cost surface and friction distance (r.cost counts in cells: multiplied by RES below)
    r.mapcalc --overwrite --quiet "${BASE}_costsurf = if(!isnull(${BASE}_cand), \
        if(isnull(v2_n), ${DEFAULT_N}, v2_n) * (1.0 + ${ALPHA} * if(isnull(v2_slope), 0.0, v2_slope)), null())"
    r.cost --overwrite --quiet -k input=${BASE}_costsurf start_raster=${BASE}_seed output=${PREFIX}_fd

    # 4. depths on the connected cells
    #    flood_depth      : connected bathtub, flat water surface (K = 0)
    #    attenuated_depth : water level lowered by K * D_f
    r.mapcalc --overwrite --quiet "${PREFIX}_flood_depth = if(!isnull(${PREFIX}_fd), ${WL0} - v2_dtm_c, null())"
    r.mapcalc --overwrite --quiet "${PREFIX}_attenuated_depth = if(!isnull(${PREFIX}_fd) && \
        (${WL0} - ${K} * ${RES} * ${PREFIX}_fd) > ${DTM}, (${WL0} - ${K} * ${RES} * ${PREFIX}_fd) - v2_dtm_c, null())"

    for OUT in flood_depth attenuated_depth; do
        r.out.gdal --quiet -c input=${PREFIX}_${OUT} output="${OUTDIR}/${PREFIX}_${OUT}.tif" \
            format=GTiff createopt="COMPRESS=DEFLATE" --overwrite
    done
    g.remove -f --quiet type=raster name="${BASE}_cand,${BASE}_seed,${BASE}_costsurf"
    echo ">>> Completed: ${PREFIX}"
}

# ---------- static layers, computed once ----------
g.region raster=${DTM}
eval "$(g.region -g)"
RES=${ewres}   # r.cost accumulates per cell; x RES gives metres (RES = 1 for the 1 m Lecce DTM)

# Manning's n must be in s m^(-1/3) (e.g. 0.013, 0.03). Rescale if the layer is stored x 1000.
N_MAX=$(r.univar -g map=${ROUGHNESS} | grep '^max=' | cut -d= -f2)
if awk -v m="${N_MAX}" 'BEGIN{exit !(m > 1)}'; then
    echo ">>> ${ROUGHNESS} looks scaled (max = ${N_MAX}); dividing by 1000"
    r.mapcalc --overwrite --quiet "v2_n = ${ROUGHNESS} / 1000.0"
else
    r.mapcalc --overwrite --quiet "v2_n = ${ROUGHNESS}"
fi

# slope as a dimensionless grade (tan of the slope angle), on the full DTM
r.slope.aspect --overwrite --quiet elevation=${DTM} slope=v2_slope_pct format=percent
r.mapcalc --overwrite --quiet "v2_slope = v2_slope_pct / 100.0"

# depth correction: sub-datum terrain (lagoon bottoms) counted as 0 in the depth only
if [[ "${DEPTH_CORR}" == "1" ]]; then
    r.mapcalc --overwrite --quiet "v2_dtm_c = if(${DTM} < 0, 0, ${DTM})"
else
    r.mapcalc --overwrite --quiet "v2_dtm_c = ${DTM}"
fi
r.grow --overwrite --quiet input=${SHORELINE_RAST} output=v2_shore_grown radius=1.5


# ========================================
# STEP 2: FLOOD MODELLING (v2) WITH MSL DATA
# ========================================
for SCEN in "${SCENARIOS[@]}"; do
    SCEN_LOWER=$(echo "$SCEN" | tr '[:upper:]' '[:lower:]')
    OUTPUT_SUBDIR="${EXPORT_DIR}/projection_${SCEN_LOWER}"
    mkdir -p "${OUTPUT_SUBDIR}"
    for YEAR in "${TARGET_YEARS[@]}"; do
        MSL_RAST="MSL_${TAG}_${SCEN}_${YEAR}"
        BASE="base_msl_${TAG}_${SCEN_LOWER}_${YEAR}"
        attenuated_flood "${MSL_RAST}" "${BASE}" "${OUTPUT_SUBDIR}"
    done
done
echo "=============================================="
echo "v2 MSL results (K=${K}, ALPHA=${ALPHA}) in: ${EXPORT_DIR}/projection_*/"
echo "=============================================="
