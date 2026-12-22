## reproduce_results.R
##
## Main entry point for the MMFR-reproducibility package.
## Regenerates Figures 2-6 into outputs/figures/main/ from the aggregated
## data in data/figure_data/.
##
## Usage (from the repository root):
##   Rscript reproduce_results.R

repo_root <- getwd()
stopifnot(dir.exists(file.path(repo_root, "data")),
          dir.exists(file.path(repo_root, "scripts")))

scripts <- sort(list.files(file.path(repo_root, "scripts", "figures"),
                            pattern = "\\.R$", full.names = TRUE))
for (s in scripts) {
  cat("\n==========================================================\n")
  cat("Running:", s, "\n")
  cat("==========================================================\n")
  tryCatch(
    source(s, chdir = FALSE, echo = FALSE),
    error = function(e) cat("  [FAILED]", conditionMessage(e), "\n")
  )
}

cat("\nDone. See outputs/figures/main for Figures 2-6.\n")
cat("Note: Figure 1 is a hand-drawn schematic with no underlying code or\n")
cat("data (see README.md) and is not produced by this script.\n")
