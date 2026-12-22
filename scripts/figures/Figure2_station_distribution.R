## Figure 2 -- Distribution of air quality monitoring stations and mean
## daily pollutant concentrations (2024-2026).
##
## Adapted for the public reproducibility repository: the original script
## mapped each individual station's own mean concentration, which cannot
## be shared (it would expose a restricted station's identity/location
## together with its own summary value). This version reads a coarse
## 2-degree spatial grid (data/figure_data/Figure2_concentration_grid.csv:
## grid cell center, mean concentration pooled across all stations in
## that cell, and station count) and renders it as a tiled map instead of
## individual station points. Grid cells backed by fewer than 3 stations
## were suppressed before export (singleton/pair cells would otherwise
## reveal an individual restricted station's own value), at a cost of
## 4-6% of total station coverage depending on pollutant.

library(data.table)
library(sf)
library(rnaturalearth)
library(ggplot2)
library(cowplot)

out_dir <- "outputs/figures/main"
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

grid_size <- 2  # degrees, must match the aggregation that produced the grid CSV

pollutant_spec <- list(
  "PM2.5" = list(
    breaks  = c(-Inf, 5, 15, 30, 50, 70, 100, 130, Inf),
    legend  = expression("Mean daily PM"[2.5] * " (µg/m³)"),
    title   = expression(bold("a) PM")[2.5])
  ),
  "PM10" = list(
    breaks  = c(-Inf, 10, 20, 50, 70, 100, 150, 200, Inf),
    legend  = expression("Mean daily PM"[10] * " (µg/m³)"),
    title   = expression(bold("b) PM")[10])
  ),
  "NO2" = list(
    breaks  = c(-Inf, 10, 20, 30, 40, 50, 60, 70, Inf),
    legend  = expression("Mean daily NO"[2] * " (µg/m³)"),
    title   = expression(bold("c) NO")[2])
  ),
  "O3" = list(
    breaks  = c(-Inf, 50, 70, 80, 90, 100, 130, 150, Inf),
    legend  = expression("Mean daily max 8h O"[3] * " (µg/m³)"),
    title   = expression(bold("d) O")[3])
  )
)

color_values <- c(
  "#FFFF00", "#FFA500", "#FF7F50", "#FF0000",
  "#FF00FF", "#800080", "#4B0082", "#00008B"
)

grid_tab <- fread("data/figure_data/Figure2_concentration_grid.csv")
world <- ne_countries(scale = "medium", returnclass = "sf")

plot_conc_map <- function(name, spec) {
  breaks <- spec$breaks
  labels <- paste0(head(breaks, -1), " to <", tail(breaks, -1))
  labels[1] <- paste0("<", breaks[2])
  labels[length(labels)] <- paste0("≥", breaks[length(breaks) - 1])

  cols <- color_values[seq_len(length(breaks) - 1)]
  names(cols) <- labels

  d <- grid_tab[pollutant == name]
  d[, value_cat := cut(mean_value, breaks = breaks, labels = labels, right = TRUE)]

  ggplot() +
    geom_sf(data = world, fill = "gray95", color = "black", linewidth = 0.2) +
    geom_tile(data = d, aes(x = grid_lon, y = grid_lat, fill = value_cat),
              width = grid_size, height = grid_size, alpha = 0.85) +
    scale_fill_manual(values = cols, name = spec$legend, drop = FALSE) +
    ggtitle(spec$title) +
    coord_sf(expand = FALSE) +
    theme_minimal(base_size = 15) +
    theme(
      plot.title      = element_text(size = 17, face = "bold", hjust = 0),
      legend.position = c(0.17, 0.32),
      legend.title    = element_text(size = 11.5),
      legend.text     = element_text(size = 10.5),
      legend.key.size = unit(0.9, "lines"),
      panel.background = element_rect(fill = "lightblue"),
      plot.background  = element_rect(fill = "white", color = NA),
      plot.margin      = margin(5, 5, 5, 5)
    ) +
    guides(fill = guide_legend(ncol = 2, override.aes = list(size = 3)))
}

panels <- lapply(names(pollutant_spec), function(n) plot_conc_map(n, pollutant_spec[[n]]))
panel_grid <- plot_grid(plotlist = panels, ncol = 2, align = "hv")

ggsave(
  file.path(out_dir, "Figure2_combined.png"),
  plot = panel_grid, width = 20, height = 11, dpi = 300, bg = "white"
)

cat("\nSaved Figure 2 to:\n ", out_dir, "\n")
