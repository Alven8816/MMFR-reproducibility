# qa_check.R
#
# Preprocessing: data-quality report for a combined station feature
# dataset. Read-only -- reports problems, does not modify data. This is
# the same diagnostic logic used to QA this study's combined dataset
# before model training.
#
# Checks: long-format structure (issue_date/leading_date), date-range
# completeness, duplicate keys, observation-column sanity (missing/
# negative/zero/extreme values), missingness by column, raw/imputed
# column pairs, factor/character level sanity, a few study-specific
# housekeeping flags, predictor-vs-observation correlation (a cheap
# diagnostic for "is this predictor actually informative"), and
# derived-predictor input availability.
#
# Requires your own combined dataset -- the real combined dataset used in
# this study (predictors + restricted station observations) is not
# included. A small, clearly synthetic example dataset is bundled
# (synthetic_example_observations.csv) so this script can be run and
# checked end-to-end; it is NOT real monitoring data.
#
# Usage:
#   Rscript qa_check.R [input_csv] [obs_column]
#   Rscript qa_check.R                                   # synthetic data, PM25_ug_m3
#   Rscript qa_check.R my_combined_data.csv NO2_ug_m3
#
# Output: qa_report_<basename>.txt (written next to the input file)

library(data.table)

args       <- commandArgs(trailingOnly = TRUE)
input_csv  <- if (length(args) >= 1) args[1] else file.path(getwd(), "synthetic_example_observations.csv")
obs_col    <- if (length(args) >= 2) args[2] else "PM25_ug_m3"

if (!file.exists(input_csv)) stop("Input file not found: ", input_csv)
d <- fread(input_csv)
if (!obs_col %in% names(d)) stop("Observation column not found: ", obs_col)

out_file <- file.path(dirname(input_csv),
                      paste0("qa_report_", tools::file_path_sans_ext(basename(input_csv)), ".txt"))
con <- file(out_file, open = "wt")
say <- function(...) { cat(..., "\n", file = con, sep = "") ; cat(..., "\n", sep = "") }

say("QA REPORT: ", basename(input_csv), "   generated ", as.character(Sys.time()))
say(strrep("=", 70))
say("rows: ", format(nrow(d), big.mark = ","), "   cols: ", ncol(d))

# -- 1. structure: is this long format? --------------------------------------
say("\n[1] STRUCTURE")
has_issue <- "issue_date"   %in% names(d)
has_valid <- "leading_date" %in% names(d)
has_lead  <- has_issue && has_valid
say("  issue_date present   : ", has_issue)
say("  leading_date present : ", has_valid)
if (has_lead) {
  d[, lead_day := as.integer(as.Date(leading_date) - as.Date(issue_date))]
  say("  lead_day values: ", paste(sort(unique(d$lead_day)), collapse = ", "),
      "  >> expect leads 0-5 only; any lead==-1 rows are not real forecasts and should be dropped.")
}

# -- 2. date range and completeness ------------------------------------------
say("\n[2] DATE RANGE")
dcol <- if (has_valid) "leading_date" else if ("local_date" %in% names(d)) "local_date" else NA
if (!is.na(dcol)) {
  dd <- as.Date(d[[dcol]])
  say("  ", dcol, ": ", as.character(min(dd, na.rm = TRUE)), " -> ", as.character(max(dd, na.rm = TRUE)))
  yr <- d[, .N, by = .(year = year(as.Date(get(dcol))))][order(year)]
  say("  rows by year:")
  for (i in seq_len(nrow(yr))) say("    ", yr$year[i], ": ", format(yr$N[i], big.mark = ","))
} else {
  say("  No date column found -- skipping.")
}

# -- 3. duplicates ------------------------------------------------------------
say("\n[3] DUPLICATES")
key <- intersect(c("station_id", "issue_date", "leading_date"), names(d))
if (length(key) >= 2) {
  ndup <- sum(duplicated(d, by = key))
  say("  duplicate keys (", paste(key, collapse = "+"), "): ", ndup)
  if (ndup > 0) say("  >> ACTION: resolve duplicates before modelling.")
} else {
  ndup <- NA_integer_
  say("  Not enough key columns present -- skipping.")
}

# -- 4. observation column sanity --------------------------------------------
say("\n[4] OBSERVATIONS: ", obs_col)
y <- d[[obs_col]]
say("  n missing : ", sum(is.na(y)), " (", round(100 * mean(is.na(y)), 2), "%)")
say("  n negative: ", sum(y < 0, na.rm = TRUE), "  >> negative concentrations are encoding errors")
say("  n zero    : ", sum(y == 0, na.rm = TRUE))
qs <- quantile(y, c(0, .5, .9, .99, .999, 1), na.rm = TRUE)
say("  min/p50/p90/p99/p99.9/max: ", paste(round(qs, 1), collapse = " / "))
say("  >> If p99.9 and max are close, extreme values may not yet be screened/censored.")

# -- 5. missingness by column -------------------------------------------------
say("\n[5] MISSINGNESS BY COLUMN (>0% only)")
miss <- sapply(d, function(z) mean(is.na(z)))
miss <- sort(miss[miss > 0], decreasing = TRUE)
if (length(miss) == 0) say("  none") else
  for (nm in names(miss)) say("    ", sprintf("%-40s %6.2f%%", nm, 100 * miss[nm]))

# -- 6. _raw / censored pairs --------------------------------------------------
say("\n[6] _raw / censored PAIRS (post-QC datasets)")
raws <- grep("_raw$", names(d), value = TRUE)
if (length(raws) == 0) {
  say("  none found -- this looks like a pre-QC dataset.")
} else {
  for (r in raws) {
    b <- sub("_raw$", "", r)
    if (b %in% names(d))
      say(sprintf("    %-40s raw NA %5.1f%%  |  base NA %5.1f%%",
                  b, 100 * mean(is.na(d[[r]])), 100 * mean(is.na(d[[b]]))))
  }
}

# -- 7. factor/character levels -----------------------------------------------
say("\n[7] FACTOR / CHARACTER LEVELS")
for (nm in names(d)) {
  v <- d[[nm]]
  if (is.factor(v) || is.character(v)) {
    lv <- unique(as.character(v))
    say(sprintf("    %-30s %4d levels", nm, length(lv)))
    if (any(lv == "", na.rm = TRUE)) say("      >> ACTION: empty-string level present. Recode to NA.")
  }
}

# -- 8. predictor vs. observation correlation (cheap diagnostic) -------------
say("\n[8] PREDICTOR vs OBSERVATION CORRELATION")
say("  Low |rho| flags predictors that may not carry much signal for this target.")
cand_cols <- grep("column|surface|particulate|aerosol|ozone|wind|temp|tmax|tmin|pressure",
                   names(d), value = TRUE, ignore.case = TRUE)
cand_cols <- setdiff(cand_cols, obs_col)
for (cc in cand_cols) {
  if (is.numeric(d[[cc]])) {
    r <- suppressWarnings(cor(d[[cc]], y, use = "complete.obs", method = "spearman"))
    flag <- if (!is.na(r) && abs(r) < 0.25) "   <-- WEAK" else ""
    say(sprintf("    %-40s rho = %6.3f%s", cc, r, flag))
  }
}

# -- 9. derived-predictor input availability ----------------------------------
say("\n[9] DERIVED-PREDICTOR INPUT AVAILABILITY")
need <- c("wind_u", "wind_v", "tmax", "tmin", "pressure_hp")
for (nm in need) say("    ", sprintf("%-16s %s", nm, if (nm %in% names(d)) "present" else "MISSING"))

say("\nstations: ", if ("station_id" %in% names(d)) format(length(unique(d$station_id)), big.mark = ",") else "n/a")

close(con)
cat("\nSaved:", out_file, "\n")
