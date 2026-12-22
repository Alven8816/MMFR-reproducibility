## Figure 5 -- Sequential reductions in RMSE across MMFR tiers by station
## urbanicity.
##
## Adapted for the public reproducibility repository: the original script
## computed these statistics from restricted record-level Tier 2/Tier 3
## prediction files (individual station-level observation-prediction
## pairs). This version reads the already-aggregated pollutant x
## urban-rural-class x tier RMSE table
## (data/figure_data/Figure5_urban_tier_metrics.csv -- each cell pooled
## over hundreds of stations, minimum 419) and reproduces only the
## plotting step; the numbers are identical to the original manuscript
## figure. The "All" reference line uses the same pooled overall values
## reported elsewhere in the manuscript.

library(data.table)
library(ggplot2)

fig_dir <- "outputs/figures/main"
dir.create(fig_dir, showWarnings = FALSE, recursive = TRUE)

poll_order <- c("PM2.5", "PM10", "NO2", "O3")
strip_labels <- c(
  "PM2.5" = "PM[2.5]",
  "PM10"  = "PM[10]",
  "NO2"   = "NO[2]",
  "O3"    = "O[3]"
)

urban_dt <- fread("data/figure_data/Figure5_urban_tier_metrics.csv")

overall_rmse <- data.table(
  pollutant = rep(poll_order, each = 3L),
  tier      = rep(c("Tier 1", "Tier 1+2", "Tier 1+2+3"), times = 4L),
  rmse = c(
    11.39, 10.51,  9.02,
    25.82, 23.09, 20.07,
    11.16, 10.65,  8.50,
    18.07, 17.25, 15.11
  )
)

all_rows <- overall_rmse[, .(urban_rural_class = "All", tier, pollutant, rmse)]

plot_dat <- rbindlist(list(
  urban_dt[, .(urban_rural_class, tier, pollutant, rmse)],
  all_rows
), use.names = TRUE, fill = TRUE)

plot_dat[, urban_rural_class := factor(
  urban_rural_class,
  levels = c("All", "rural", "sub-urban", "urban"),
  labels = c("All", "Rural", "Sub-urban", "Urban")
)]
plot_dat <- plot_dat[!is.na(urban_rural_class)]
plot_dat[, pollutant := factor(pollutant, levels = poll_order)]
plot_dat[, tier_num := as.integer(factor(tier, levels = c("Tier 1", "Tier 1+2", "Tier 1+2+3")))]

plot_dat[, rank_in_panel := rank(-rmse, ties.method = "first"), by = .(pollutant, tier_num)]
plot_dat[, label_vjust := ifelse(rank_in_panel %in% c(1L, 3L), -0.9, 1.9)]

plot_dat[order(pollutant, urban_rural_class, tier_num),
         rmse_prev := shift(rmse, 1L, type = "lag"),
         by = .(pollutant, urban_rural_class)]
plot_dat[, pct_red := round(100 * (rmse_prev - rmse) / rmse_prev, 1)]

x_jitter <- c("All" = -0.22, "Rural" = -0.07, "Sub-urban" = 0.07, "Urban" = 0.22)

annot <- plot_dat[!is.na(pct_red), .(
  pollutant         = pollutant,
  urban_rural_class = urban_rural_class,
  x_pos = tier_num - 0.5 + x_jitter[as.character(urban_rural_class)],
  y_pos = (rmse + rmse_prev) / 2,
  label = sprintf("-%s%%", pct_red)
)]
annot[, pollutant := factor(pollutant, levels = poll_order)]

class_colors <- c(
  "All"       = "#2166ac",
  "Rural"     = "#1b7837",
  "Sub-urban" = "#f1a340",
  "Urban"     = "#762a83"
)
class_lty <- c(
  "All"       = "dashed",
  "Rural"     = "solid",
  "Sub-urban" = "solid",
  "Urban"     = "solid"
)

lvls <- levels(plot_dat$urban_rural_class)

p <- ggplot(plot_dat, aes(x = tier_num, y = rmse,
                           color    = urban_rural_class,
                           group    = urban_rural_class,
                           linetype = urban_rural_class)) +
  geom_line(linewidth = 0.85) +
  geom_point(aes(fill = urban_rural_class),
             shape = 21, color = "white", size = 3.2, stroke = 1.1) +
  geom_text(aes(label = sprintf("%.1f", rmse), vjust = label_vjust),
            hjust = 0.5, size = 2.6, show.legend = FALSE) +
  geom_text(
    data = annot,
    aes(x = x_pos, y = y_pos, label = label, color = urban_rural_class),
    size = 2.5, fontface = "italic", show.legend = FALSE
  ) +
  facet_wrap(~pollutant, ncol = 2L, scales = "free_y",
             labeller = as_labeller(strip_labels, default = label_parsed)) +
  scale_x_continuous(breaks = 1:3,
                     labels = c("Tier 1", "Tier 1+2", "Tier 1+2+3"),
                     limits = c(0.65, 3.55)) +
  scale_y_continuous(expand = expansion(mult = c(0.12, 0.25))) +
  scale_color_manual(values = class_colors, name = NULL) +
  scale_fill_manual(values  = class_colors, name = NULL, guide = "none") +
  scale_linetype_manual(values = class_lty,  name = NULL, guide = "none") +
  guides(
    color = guide_legend(
      override.aes = list(
        linetype = unname(class_lty[lvls]),
        fill     = unname(class_colors[lvls]),
        shape    = 21,
        size     = 3.5
      )
    )
  ) +
  labs(x = NULL,
       y = expression("RMSE (" * mu * "g m"^{-3} * ")")) +
  theme_bw(base_size = 13) +
  theme(
    strip.text         = element_text(face = "bold", size = 13, colour = "black"),
    strip.background   = element_rect(fill = "grey92", colour = "grey60",
                                      linewidth = 0.4),
    axis.title.y       = element_text(size = 12),
    axis.text.x        = element_text(size = 11, colour = "black"),
    axis.text.y        = element_text(size = 11, colour = "black"),
    axis.ticks         = element_line(linewidth = 0.35, colour = "grey40"),
    panel.grid.major.x = element_blank(),
    panel.grid.major.y = element_line(linewidth = 0.30, colour = "grey85"),
    panel.grid.minor   = element_blank(),
    panel.border       = element_rect(linewidth = 0.5, colour = "grey40"),
    legend.position    = "bottom",
    legend.text        = element_text(size = 12),
    legend.key.size    = unit(0.6, "cm"),
    plot.margin        = margin(8, 14, 6, 6)
  )

ggsave(file.path(fig_dir, "Figure5_tier_rmse_by_urbanicity.png"),
       plot = p, width = 12, height = 10, dpi = 300, bg = "white")

cat("Saved Figure 5 to:", file.path(fig_dir, "Figure5_tier_rmse_by_urbanicity.png"), "\n")
