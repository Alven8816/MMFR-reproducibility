# combine_point_features.R
#
# Combines the per-date point_features_<date>.feather files produced by
# acquire_cams_gfs_at_points.py into a single dataset.
#
# Adapted from the original production combine step for public release:
# relative paths only; the original additionally stitched in a legacy
# data vintage file specific to this study's internal history, which is
# omitted here as it is not generically reproducible.
#
# Schema normalisation per file avoids Arrow dictionary-type unification
# errors when many per-date files (with factor-like columns) are opened
# together as one dataset.

library(arrow)
library(dplyr)

SCRIPT_DIR     <- getwd()
PROCESSING_DIR <- file.path(SCRIPT_DIR, "acquired_data", "processing")
OUT_DIR        <- file.path(SCRIPT_DIR, "acquired_data", "combined")
dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)

feather_files <- list.files(
  PROCESSING_DIR,
  pattern    = "^point_features_.*\\.feather$",
  recursive  = TRUE,
  full.names = TRUE
)

cat(sprintf("Found %d point_features_*.feather files\n", length(feather_files)))
if (length(feather_files) == 0L) {
  stop("No feather files found under ", PROCESSING_DIR,
       " -- run acquire_cams_gfs_at_points.py first.")
}

normalize_table <- function(f) {
  read_feather(f, as_data_frame = FALSE) |>
    mutate(
      station_id   = cast(station_id,   utf8()),
      utc_date     = cast(utc_date,     date32()),
      issue_date   = cast(issue_date,   date32()),
      leading_date = cast(leading_date, date32())
    ) |>
    compute()
}

out_file      <- file.path(OUT_DIR, "all_point_features.feather")
temp_norm_dir <- file.path(OUT_DIR, "_normalized_parts")
dir.create(temp_norm_dir, showWarnings = FALSE)

for (i in seq_along(feather_files)) {
  f_out <- file.path(temp_norm_dir, sprintf("part_%04d.feather", i))
  if (file.exists(f_out)) next   # resume: skip already-written files

  tbl <- normalize_table(feather_files[i])
  write_feather(tbl, f_out, compression = "lz4")
  rm(tbl)
}

# Arrow's parallel file scanner can throw "Call to R from non-R thread"
# when many files are opened together; single-threaded mode avoids this.
old_cpu <- arrow::cpu_count()
arrow::set_cpu_count(1L)

open_dataset(list.files(temp_norm_dir, pattern = "\\.feather$", full.names = TRUE),
             format = "feather") |>
  as_record_batch_reader() |>
  write_feather(out_file, compression = "lz4")

arrow::set_cpu_count(old_cpu)
unlink(temp_norm_dir, recursive = TRUE)

cat(sprintf("Done. %s\n", out_file))
cat(sprintf("File size: %.2f MB\n", file.info(out_file)$size / 1e6))

check <- open_dataset(out_file, format = "feather")
n     <- check |> select(station_id) |> collect() |> nrow()
cat(sprintf("Rows: %s | Columns: %d\n", format(n, big.mark = ","), length(check$schema)))
