## Figure 4 -- Forecast RMSE of the ML bias-correction model and benchmark
## products (CAMS, GEOS-CF, Aurora, Null) for four daily average air
## pollutants across continents.
##
## Adapted for the public reproducibility repository: the original script
## computed these statistics from restricted record-level prediction and
## benchmark-product files (individual station-level observation-prediction
## pairs). This version reads the already-aggregated pollutant x continent
## x method RMSE table (data/figure_data/Figure4_method_metrics.csv) and
## reproduces only the plotting step; the numbers are identical to the
## original manuscript figure.
##
## Note: a small number of (pollutant, continent) cells are backed by very
## few stations (e.g. Africa has only 1 PM2.5 station; Oceania has 2-4
## stations for several pollutants) -- this matches the published figure
## itself, which also reports these cells.

library(data.table)
library(ggplot2)

fig_dir <- "outputs/figures/main"
dir.create(fig_dir, showWarnings = FALSE, recursive = TRUE)

method_metrics <- fread("data/figure_data/Figure4_method_metrics.csv")

benchmark_labels <- c(cams = "CAMS", geoscf = "GEOS-CF", aurora = "Aurora", null = "Null")
method_levels <- c("ML", unname(benchmark_labels))
method_legend_labels <- c(
  "ML" = "This study", "CAMS" = "CAMS", "GEOS-CF" = "GEOS-CF",
  "Aurora" = "Aurora", "Null" = "Mean baseline"
)

pollutant_order <- c("PM2.5", "PM10", "NO2", "O3")
continent_order <- c("Global", "Africa", "Americas", "Asia", "Europe", "Oceania")

method_metrics[, pollutant := factor(pollutant, levels = pollutant_order)]
method_metrics[, continent := factor(continent, levels = continent_order)]
method_metrics[, method := factor(method, levels = method_levels)]

## Pre-compute non-overlapping label y-positions (sort bars by RMSE within
## each (continent, pollutant) group, push each label up by >= 15% of the
## group max above the previous one).
method_metrics[, label_y := {
  ord     <- order(rmse)
  ya      <- rmse[ord]
  min_gap <- max(rmse, na.rm = TRUE) * 0.15
  for (i in seq_along(ya)[-1L]) {
    if (ya[i] < ya[i - 1L] + min_gap) ya[i] <- ya[i - 1L] + min_gap
  }
  out      <- numeric(length(rmse))
  out[ord] <- ya
  out
}, by = .(continent, pollutant)]

method_colors <- c(
  "ML" = "#C44E52", "CAMS" = "#4C72B0", "GEOS-CF" = "#DD8452",
  "Aurora" = "#55A868", "Null" = "#8172B2"
)

pollutant_xlabels <- c(
  "PM2.5" = expression(PM[2.5]),
  "PM10"  = expression(PM[10]),
  "NO2"   = expression(NO[2]),
  "O3"    = expression(O[3])
)

dodge_w <- 0.8

p <- ggplot(method_metrics, aes(x = pollutant, y = rmse, fill = method)) +
  geom_col(position = position_dodge(width = dodge_w), width = dodge_w,
           color = "black", linewidth = 0.25) +
  geom_text(
    aes(y = label_y, label = sprintf("%.1f", rmse)),
    position = position_dodge(width = dodge_w),
    vjust = -0.25, size = 3.4, fontface = "plain", family = "sans"
  ) +
  facet_wrap(~continent, ncol = 3, scales = "free_y",
             labeller = labeller(continent = function(x) x)) +
  scale_fill_manual(
    values = method_colors,
    breaks = method_levels,
    labels = method_legend_labels[method_levels],
    name = NULL,
    drop = FALSE
  ) +
  scale_x_discrete(labels = pollutant_xlabels) +
  scale_y_continuous(expand = expansion(mult = c(0, 0.32))) +
  labs(
    x = NULL,
    y = expression("RMSE (" * mu * "g m"^{-3} * ")")
  ) +
  theme_bw(base_size = 15) +
  theme(
    strip.text         = element_text(face = "bold", size = 15, colour = "black"),
    strip.background   = element_rect(fill = "grey92", colour = "grey60", linewidth = 0.4),
    axis.title.y       = element_text(size = 15, margin = margin(r = 8)),
    axis.text.x        = element_text(size = 14, colour = "black"),
    axis.text.y        = element_text(size = 13, colour = "black"),
    axis.ticks         = element_line(linewidth = 0.35, colour = "grey40"),
    panel.grid.major.x = element_blank(),
    panel.grid.major.y = element_line(linewidth = 0.3, colour = "grey85"),
    panel.grid.minor   = element_blank(),
    panel.border       = element_rect(linewidth = 0.5, colour = "grey40"),
    legend.position    = "bottom",
    legend.text        = element_text(size = 13),
    legend.key.size    = unit(0.55, "cm"),
    legend.spacing.x   = unit(0.4, "cm"),
    plot.margin        = margin(8, 10, 6, 6)
  )

ggsave(file.path(fig_dir, "Figure4_model_improvement.png"),
       plot = p, width = 15, height = 9, dpi = 300, bg = "white")

cat("\nSaved Figure 4 to:", file.path(fig_dir, "Figure4_model_improvement.png"), "\n")
