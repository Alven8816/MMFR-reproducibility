# qc_filter_observations.R
#
# Preprocessing: quality-control filtering of raw pollutant observations.
# These are the exact QC rules applied to this study's station data before
# model training. Consolidated here into one parameterized script covering
# all four pollutants (the original production code had one near-identical
# script per pollutant; the only real differences are the column name,
# the two thresholds, and a country-specific exception for PM10).
#
# Rules (per pollutant):
#   1. Remove rows above THRESHOLD_GLOBAL -- physically implausible /
#      encoding errors.
#   2. PM10 only: additionally remove South Korea (KOR) rows above
#      THRESHOLD_KOR. This country-specific exception exists because KOR's
#      PM10 reports show a bimodal distribution with a gap at ~300 ug/m3,
#      consistent with a unit/encoding issue in that subset rather than a
#      true pollution event.
#   3. Remaining rows above THRESHOLD_CAP: keep the row but cap the value
#      at THRESHOLD_CAP for training, save the original in a `_raw` column,
#      and flag it in a `<pollutant>_obs_censored` column.
#
# Requires your own station observation data -- the real observations used
# in this study are restricted and not included. A small, clearly
# synthetic example dataset is bundled (synthetic_example_observations.csv)
# so this script can be run and checked end-to-end; it is NOT real
# monitoring data and its "findings" are meaningless -- it exists only to
# exercise every code path (global removal, country-specific removal,
# censoring/capping).
#
# Required input columns: station_id, country_iso3, and one column per
# pollutant (PM25_ug_m3, NO2_ug_m3, O3_max_8h_ug_m3, PM10_ug_m3).
#
# Usage:
#   Rscript qc_filter_observations.R [input_csv] [pollutant]
#   Rscript qc_filter_observations.R                        # synthetic data, pm25
#   Rscript qc_filter_observations.R my_data.csv no2
#   Rscript qc_filter_observations.R my_data.csv all        # run all 4 pollutants

library(data.table)

qc_specs <- list(
  pm25 = list(col = "PM25_ug_m3",      threshold_global = 1000, threshold_cap = 500, threshold_kor = NA),
  no2  = list(col = "NO2_ug_m3",       threshold_global = 1000, threshold_cap = 500, threshold_kor = NA),
  o3   = list(col = "O3_max_8h_ug_m3", threshold_global = 1000, threshold_cap = 500, threshold_kor = NA),
  pm10 = list(col = "PM10_ug_m3",      threshold_global = 2000, threshold_cap = 500, threshold_kor = 300)
)

qc_filter <- function(dt, pollutant) {
  spec <- qc_specs[[pollutant]]
  if (is.null(spec)) stop("Unknown pollutant: ", pollutant,
                           " (expected one of: ", paste(names(qc_specs), collapse = ", "), ")")
  col          <- spec$col
  raw_col      <- paste0(col, "_raw")
  censored_col <- paste0(pollutant, "_obs_censored")
  if (!col %in% names(dt)) stop("Column not found in input: ", col)

  n_raw <- nrow(dt)
  n_na  <- sum(is.na(dt[[col]]))
  not_na <- !is.na(dt[[col]])

  # --- Step 1: remove physically implausible / encoding-error rows ---
  # (NA target values are left alone here -- missingness is a separate
  # concern from an implausible/out-of-range value; see qa_check.R.)
  remove_global <- not_na & dt[[col]] > spec$threshold_global
  remove_kor <- if (!is.na(spec$threshold_kor)) {
    not_na & dt$country_iso3 == "KOR" & dt[[col]] > spec$threshold_kor
  } else {
    rep(FALSE, n_raw)
  }
  to_remove <- remove_global | remove_kor

  cat(sprintf("\n[%s] Raw rows: %d (%d with missing %s)\n", toupper(pollutant), n_raw, n_na, col))
  cat(sprintf("[%s] Removed: %d global > %s", pollutant, sum(remove_global & !remove_kor), spec$threshold_global))
  if (!is.na(spec$threshold_kor)) cat(sprintf(", %d KOR > %s", sum(remove_kor), spec$threshold_kor))
  cat(sprintf(" -- total %d (%.4f%%)\n", sum(to_remove), 100 * sum(to_remove) / n_raw))

  # --- Step 2: keep remaining rows, preserve raw values before capping ---
  dt_clean <- dt[!to_remove]
  dt_clean[[raw_col]] <- dt_clean[[col]]

  # --- Step 3: flag and cap remaining extreme values ---
  not_na_clean <- !is.na(dt_clean[[col]])
  censor_mask <- not_na_clean & dt_clean[[col]] > spec$threshold_cap
  if (!is.na(spec$threshold_kor)) censor_mask <- censor_mask & dt_clean$country_iso3 != "KOR"

  dt_clean[[censored_col]] <- censor_mask
  dt_clean[censor_mask, (col) := spec$threshold_cap]

  cat(sprintf("[%s] Censored (capped at %s): %d rows\n", pollutant, spec$threshold_cap, sum(censor_mask)))
  cat(sprintf("[%s] Retained: %d rows, %d stations\n", pollutant, nrow(dt_clean),
              uniqueN(dt_clean$station_id)))

  x <- dt_clean[[col]]
  q <- quantile(x, c(0, 0.5, 0.95, 0.99, 1), na.rm = TRUE)
  cat(sprintf("[%s] Post-QC distribution -- min=%.1f median=%.1f p95=%.1f p99=%.1f max=%.1f\n",
              pollutant, q[1], q[2], q[3], q[4], q[5]))

  dt_clean
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
input_csv <- if (length(args) >= 1) args[1] else file.path(getwd(), "synthetic_example_observations.csv")
pollutant <- if (length(args) >= 2) args[2] else "pm25"

if (!file.exists(input_csv)) stop("Input file not found: ", input_csv)
dt <- fread(input_csv)

pollutants_to_run <- if (pollutant == "all") names(qc_specs) else pollutant

for (p in pollutants_to_run) {
  result  <- qc_filter(dt, p)
  out_csv <- sub("\\.csv$", paste0("_", p, "_qc.csv"), input_csv)
  fwrite(result, out_csv)
  cat(sprintf("[%s] Saved: %s\n", p, out_csv))
}
