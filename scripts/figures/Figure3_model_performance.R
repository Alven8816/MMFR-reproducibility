## Figure 3 -- Consistency between station-observed and model-predicted
## daily concentrations for four air pollutants over lead days 0-5 at
## spatially held-out (and in-sample) stations.
##
## Adapted for the public reproducibility repository: the original script
## plotted a hexbin density of individual station-level observation-
## prediction pairs, which cannot be shared. This version instead reads:
##   - data/figure_data/Figure3_metrics.csv       (tiny per pollutant x
##     group summary: N, R2, RMSE, MBE, MAE, NMB -- identical to the
##     original manuscript figure's annotation)
##   - data/figure_data/Figure3_density_grid.csv  (a coarse 40x40 binned
##     2-D histogram of obs vs. predicted values, built from the same
##     restricted data but aggregated so no individual record can be
##     recovered: cells backed by fewer than 5 forecast records were
##     suppressed before export, at a cost of <1.4% of total density
##     mass in the worst-affected group)
## and reproduces the density visualization as a binned heatmap
## (geom_tile) rather than a hexbin of raw points. The displayed summary
## statistics are identical to the original; the visual texture of the
## density is coarser than the original hexbin (40x40 bins vs. the
## original's ~100 hexbin bins).

library(data.table)
library(ggplot2)
library(cowplot)

out_dir <- "outputs/figures/main"
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

pollutant_spec <- list(
  "PM2.5" = list(max_val = 150, base = "PM", sub = "2.5",
                  xlab = expression("Observed daily PM"[2.5] * " (µg/m³)"),
                  ylab = expression("Predicted daily PM"[2.5] * " (µg/m³)")),
  "PM10"  = list(max_val = 300, base = "PM", sub = "10",
                  xlab = expression("Observed daily PM"[10] * " (µg/m³)"),
                  ylab = expression("Predicted daily PM"[10] * " (µg/m³)")),
  "NO2"   = list(max_val = 120, base = "NO", sub = "2",
                  xlab = expression("Observed daily NO"[2] * " (µg/m³)"),
                  ylab = expression("Predicted daily NO"[2] * " (µg/m³)")),
  "O3"    = list(max_val = 200, base = "O", sub = "3",
                  xlab = expression("Observed daily O"[3] * " (µg/m³)"),
                  ylab = expression("Predicted daily O"[3] * " (µg/m³)"))
)

group_labels <- c(train = "In-sample stations", held_out = "Spatially held-out stations")
group_tags   <- c(train = "insample", held_out = "heldout")
n_bins <- 40

metrics_all <- fread("data/figure_data/Figure3_metrics.csv")
density_grid <- fread("data/figure_data/Figure3_density_grid.csv")

plot_density <- function(name, spec, letter, group_label) {
  m <- metrics_all[pollutant == name & group == group_label]
  d <- density_grid[pollutant == name & group == group_label]

  label_text <- sprintf(
    "N = %s\nR² = %.2f\nRMSE = %.2f\nMBE = %.2f\nMAE = %.2f\nBias (NMB) = %.1f%%",
    format(m$n, big.mark = ","), m$r2, m$rmse, m$mbe, m$mae, m$nmb
  )

  title_expr <- parse(text = sprintf('bold("%s) %s")[%s]', letter, spec$base, spec$sub))[[1]]

  bin_width <- spec$max_val / n_bins

  ggplot(d, aes(x = obs_value, y = pred_value, fill = count)) +
    geom_tile(width = bin_width, height = bin_width) +
    scale_fill_viridis_c(name = "Count", trans = "log10") +
    geom_abline(intercept = 0, slope = 1, linetype = "dashed", color = "grey40", linewidth = 0.6) +
    annotate(
      "label", x = spec$max_val * 0.03, y = spec$max_val * 0.99, label = label_text,
      hjust = 0, vjust = 1, size = 3.6, lineheight = 0.95,
      fill = "white", alpha = 0.85, linewidth = 0
    ) +
    coord_equal(xlim = c(0, spec$max_val), ylim = c(0, spec$max_val), expand = FALSE) +
    ggtitle(title_expr) +
    xlab(spec$xlab) +
    ylab(spec$ylab) +
    theme_bw(base_size = 13) +
    theme(
      plot.title    = element_text(size = 15, face = "bold", hjust = 0),
      legend.position = "right"
    )
}

panel_letters <- letters[seq_len(length(pollutant_spec) * length(group_labels))]
letter_i <- 0
panels <- list()

for (name in names(pollutant_spec)) {
  for (g in names(group_labels)) {
    letter_i <- letter_i + 1
    key <- paste(name, group_tags[[g]], sep = "_")
    panels[[key]] <- plot_density(name, pollutant_spec[[name]], panel_letters[letter_i], group_labels[[g]])
  }
}

combined_plot <- plot_grid(plotlist = panels, ncol = 2, align = "hv")

ggsave(
  file.path(out_dir, "Figure3_combined.png"),
  plot = combined_plot, width = 16, height = 26, dpi = 300, bg = "white"
)

cat("\nSaved Figure 3 to:\n ", out_dir, "\n")
