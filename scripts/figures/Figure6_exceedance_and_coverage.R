## Figure 6. MMFR exceedance-detection performance and prediction-interval
## coverage across concentration regimes.
##
## Panel a: Precision-Recall classification skill for all four pollutants
##          across three WHO threshold levels (WHO, 2xWHO, 4xWHO).
##          Error bars = 95% CI across lead days 0-5 (6 replicates).
## Panel b: 90% PI coverage (PICP) by observation regime, 2x2 pollutant facets.
##          Error bars = lead-day 95% CI (6 lead days as replicates).
##
## Adapted for the public reproducibility repository: the original script
## computed these statistics from restricted record-level prediction files
## (Tier 3 final_calibrated.fst, individual station-level obs/pred pairs).
## This version reads the already-aggregated, lead-day-level summary of
## that computation (data/figure_data/Figure6_classification_summary.csv,
## data/figure_data/Figure6_coverage_summary.csv) and reproduces only the
## plotting step; the numbers are identical to the original manuscript figure.

library(data.table)
library(ggplot2)
library(scales)
library(cowplot)

fig_dir <- "outputs/figures/main"
dir.create(fig_dir, showWarnings = FALSE, recursive = TRUE)

poll_order  <- c("pm25", "pm10", "o3", "no2")
poll_labels <- c(pm25 = "PM[2.5]", pm10 = "PM[10]", o3 = "O[3]", no2 = "NO[2]")

regime_order  <- c("ordinary", "p90-p95", "p95-p99", ">p99")
regime_labels <- c(
  "ordinary"  = "Ordinary",
  "p90-p95"   = "High",
  "p95-p99"   = "Very high",
  ">p99"      = "Extreme"
)

theme_nature <- function(base = 14) {
  theme_bw(base_size = base) +
    theme(
      panel.grid.major   = element_line(color = "grey92", linewidth = 0.35),
      panel.grid.minor   = element_blank(),
      panel.border       = element_rect(color = "grey60", linewidth = 0.5),
      strip.background   = element_rect(fill = "grey97", color = "grey60", linewidth = 0.5),
      strip.text         = element_text(face = "bold", size = base - 0.5, color = "grey10"),
      axis.text          = element_text(size = base - 1.5, color = "black"),
      axis.title         = element_text(size = base - 0.5, color = "black"),
      axis.ticks         = element_line(color = "grey60", linewidth = 0.4),
      legend.text        = element_text(size = base - 2),
      legend.title       = element_text(size = base - 1.5, face = "bold"),
      legend.key.size    = unit(0.45, "cm"),
      legend.background  = element_blank(),
      legend.key         = element_blank(),
      plot.margin        = margin(4, 8, 4, 4)
    )
}

# ---------------------------------------------------------------------------
# Panel a data: classification skill (already pooled/aggregated across lead days)
# ---------------------------------------------------------------------------

skill <- fread("data/figure_data/Figure6_classification_summary.csv")
skill[, poll_lbl   := factor(poll_labels[poll], poll_labels)]
skill[, thresh_lbl := factor(threshold_name, c("who", "x2", "x4"),
                              labels = c("T", "2T", "4T"))]

skill_long <- melt(
  skill,
  id.vars      = c("poll", "poll_lbl", "thresh_lbl"),
  measure.vars = list(
    value = c("Recall_mean", "Precision_mean", "F1_mean"),
    ci_lo = c("Recall_CI95lo", "Precision_CI95lo", "F1_CI95lo"),
    ci_hi = c("Recall_CI95hi", "Precision_CI95hi", "F1_CI95hi")
  ),
  variable.name = "metric_idx",
  value.name    = c("value", "ci_lo", "ci_hi")
)
skill_long[, metric := factor(
  c("Recall", "Precision", "F1")[as.integer(metric_idx)],
  levels = c("Recall", "Precision", "F1")
)]

# ---------------------------------------------------------------------------
# Panel b data: PI coverage (already pooled/aggregated across lead days)
# ---------------------------------------------------------------------------

cov_all <- fread("data/figure_data/Figure6_coverage_summary.csv")
cov_all[, PICP      := PICP_mean]
cov_all[, MPIW      := MPIW_mean]
cov_all[, PICP_ci_lo := PICP_CI95lo]
cov_all[, PICP_ci_hi := PICP_CI95hi]
cov_all[, regime_lbl := factor(regime_labels[regime], levels = regime_labels[regime_order])]
cov_all[, poll_lbl    := factor(poll_labels[poll], poll_labels)]
cov_all[, picp_pct    := round(PICP * 100, 1)]
cov_all[, picp_lbl    := paste0(picp_pct, "%")]

# ---------------------------------------------------------------------------
# Panel a -- Metric vs threshold line plot, Nature style, 2x2 pollutant facets
# ---------------------------------------------------------------------------

make_panel_a <- function() {
  metric_colors <- c(Recall = "#E64B35", Precision = "#4DBBD5", F1 = "#00A087")
  metric_shapes <- c(Recall = 16, Precision = 17, F1 = 15)

  ggplot(skill_long,
         aes(x = thresh_lbl, y = value,
             color = metric, shape = metric, group = metric)) +
    facet_wrap(~ poll_lbl, nrow = 2, ncol = 2, labeller = label_parsed) +
    geom_hline(yintercept = 0.5, linetype = "dotted", color = "grey70", linewidth = 0.45) +
    geom_errorbar(aes(ymin = ci_lo, ymax = ci_hi),
                  width = 0.18, linewidth = 0.5, alpha = 0.72) +
    geom_line(linewidth = 0.88, alpha = 0.82) +
    geom_point(size = 3.2, stroke = 0.5) +
    scale_color_manual(name = "Metric", values = metric_colors) +
    scale_shape_manual(name = "Metric", values = metric_shapes) +
    scale_y_continuous(
      limits = c(0, 1),
      breaks = seq(0, 1, 0.2),
      labels = scales::percent_format(accuracy = 1),
      expand = expansion(mult = c(0.02, 0.05))
    ) +
    scale_x_discrete(expand = expansion(add = 0.45)) +
    labs(x = "Threshold", y = "Metric value") +
    theme_nature() +
    theme(
      legend.position  = "right",
      legend.box       = "vertical",
      legend.spacing.y = unit(0.1, "cm"),
      axis.text.x      = element_text(angle = 0, hjust = 0.5, size = 12)
    ) +
    guides(
      color = guide_legend(override.aes = list(linewidth = 1.2)),
      shape = guide_legend(override.aes = list(size = 3))
    )
}

# ---------------------------------------------------------------------------
# Panel b -- PI coverage horizontal bars, Nature style
# ---------------------------------------------------------------------------

make_panel_b <- function() {
  ggplot(cov_all, aes(x = regime_lbl, y = PICP)) +
    facet_wrap(~ poll_lbl, nrow = 2, ncol = 2, labeller = label_parsed) +
    geom_col(fill = "#2C6FAC", width = 0.6, alpha = 0.88) +
    geom_errorbar(
      aes(ymin = PICP_ci_lo, ymax = PICP_ci_hi),
      width = 0.22, linewidth = 0.65, color = "grey25"
    ) +
    geom_text(
      aes(y = PICP_ci_hi, label = picp_lbl),
      vjust = -0.35, size = 4.0, color = "#2C6FAC", fontface = "bold"
    ) +
    scale_y_continuous(
      limits = c(0, 1.18),
      breaks = seq(0, 1, 0.2),
      labels = percent_format(accuracy = 1),
      expand = expansion(mult = c(0, 0))
    ) +
    labs(x = NULL, y = "Coverage probability (PICP)") +
    theme_nature() +
    theme(
      legend.position    = "none",
      panel.grid.major.x = element_blank(),
      axis.text.x        = element_text(size = 12, lineheight = 0.9)
    )
}

# ---------------------------------------------------------------------------
# Compose and save
# ---------------------------------------------------------------------------

pa <- make_panel_a()
pb <- make_panel_b()

panels <- plot_grid(
  pa, pb,
  ncol = 2,
  labels         = c("a", "b"),
  label_size     = 16,
  label_fontface = "bold",
  align          = "hv", axis = "tblr",
  rel_widths     = c(1.0, 1.0)
)

out_path <- file.path(fig_dir, "Figure6_exceedance_and_coverage.png")
ggsave(out_path, panels, width = 16, height = 9, dpi = 300, bg = "white")
cat("Saved:", out_path, "\n")
cat("Done.\n")
