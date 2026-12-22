# MMFR Reproducibility Package

Reproducibility materials for the Environmental Science & Technology (ES&T)
manuscript evaluating a multi-tier global air quality forecasting framework
("MMFR") for PM2.5, PM10, NO2 and O3, against CAMS, GEOS-CF and Microsoft
Aurora benchmark products.

This package is scoped to the manuscript's **6 main figures**.

## What this repository is

| # | Title | In this repository |
|---|---|---|
| 1 | Model structure of the MMFR forecasting framework | Not applicable -- a hand-drawn schematic diagram with no underlying code or data |
| 2 | Distribution of air quality monitoring stations and mean daily pollutant concentrations | **Reproducible** from a 2-degree spatial grid |
| 3 | Consistency between station-observed and model-predicted daily concentrations, held-out stations | **Reproducible** from a binned observed-vs-predicted density grid |
| 4 | Forecast RMSE of the ML bias-correction model and benchmark products across continents | **Reproducible** from pollutant x continent x method RMSE table |
| 5 | Sequential reductions in RMSE across MMFR tiers by station urbanicity | **Reproducible** from pollutant x urbanicity x tier RMSE table |
| 6 | MMFR exceedance-detection performance and prediction-interval coverage across concentration regimes | **Reproducible** from pollutant x threshold/regime classification and coverage summaries |

Figure 1 is a hand-drawn schematic with no underlying code or data and is
out of scope.

It also includes, under `scripts/data acquisition/` and
`scripts/preprocessing/`, the scripts used to **collect, assemble, and
quality-control predictor variables and observations** (CAMS, GFS, Aurora,
static country/climate features, QC filtering, data-quality checks) --
see each folder's own README for details and scope.

It does **not** include:
- The MMFR forecasting model implementation, training code, bias-correction
  algorithms, or any trained model objects (proprietary).
- Bespoke engineered features specific to the forecasting model (e.g. a
  stagnation index, hemisphere-aware season encoding) -- these are
  feature engineering, not data acquisition, and are excluded for the
  same reason the model itself is.
- Raw or processed monitoring-station observations, or any individual
  station-level observation-prediction pairs (restricted by data-sharing
  agreements; not redistributable).
- Operational/deployment pipeline code, credentials, or internal paths.
- Supplementary figures, tables, or scripts (out of scope for this package;
  see the journal's supplementary materials for those).

## How the data in `data/figure_data/` was derived, and why it's safe to share

Figures 4-6 were always computed from statistics already pooled across many
stations (by continent, urbanicity class, or forecast threshold/regime), so
those CSVs are simple exports of that pooled computation.

Figures 2 and 3 originally plotted individual-station or individual-record
values. To make them reproducible without exposing any single restricted
station's data, each was re-aggregated to a coarser level, with an explicit
check for small groups before export:

- **Figure 2** (`Figure2_concentration_grid.csv`): station-level means were
  pooled onto a 2-degree spatial grid (mean concentration + station count
  per cell). Grid cells backed by fewer than 3 stations were dropped before
  export -- a singleton or pair-station cell would otherwise reveal that
  specific station's (or pair's) own value. This removes 4-6% of station
  coverage depending on pollutant, concentrated in the sparsest regions.
- **Figure 3** (`Figure3_density_grid.csv`): the observed-vs-predicted
  scatter was pooled onto a 40x40 bin 2-D histogram per pollutant/station
  group (bin counts, not individual points). Bins with fewer than 5
  contributing forecast records were dropped before export -- this removes
  under 1.4% of total density mass in the worst-affected group (most
  groups lose well under 0.5%), concentrated in the rare high-concentration
  tails.

No file in `data/figure_data/` allows an individual monitoring station's
observations to be reconstructed.

## Repository structure

```
MMFR-reproducibility/
├── README.md
├── requirements.txt            R package dependencies
├── reproduce_results.R         Main entry point -- regenerates all 5 figures
├── data/
│   ├── data_sources.csv                     Data sources + public access info
│   └── figure_data/
│       ├── Figure2_concentration_grid.csv     Input to Figure 2 (2-degree grid)
│       ├── Figure3_density_grid.csv           Input to Figure 3 (binned density)
│       ├── Figure3_metrics.csv                Input to Figure 3 (N/R2/RMSE/MBE/MAE/NMB)
│       ├── Figure4_method_metrics.csv         Input to Figure 4 (pollutant x continent x method)
│       ├── Figure5_urban_tier_metrics.csv     Input to Figure 5 (pollutant x urbanicity x tier)
│       ├── Figure6_classification_summary.csv Input to Figure 6, panel a
│       └── Figure6_coverage_summary.csv       Input to Figure 6, panel b
├── scripts/
│   ├── figures/
│   │   ├── Figure2_station_distribution.R
│   │   ├── Figure3_model_performance.R
│   │   ├── Figure4_model_improvement.R
│   │   ├── Figure5_tier_rmse_by_urbanicity.R
│   │   └── Figure6_exceedance_and_coverage.R
│   ├── data acquisition/        Predictor-variable collection scripts (see its own README)
│   └── preprocessing/           QC filtering + data-quality checks (see its own README)
└── outputs/
    └── figures/
        └── main/                Figures 2-6 (regenerated by reproduce_results.R)
```

## Installation

Requires R (developed/tested on R 4.5.1). Install dependencies:

```r
install.packages(c("data.table", "ggplot2", "scales", "cowplot", "sf", "rnaturalearth"))
```

## Running

From the repository root:

```
Rscript reproduce_results.R
```

This regenerates all 5 figures in `outputs/figures/main/` from
`data/figure_data/`. Figures 4-6 match the manuscript's underlying numbers
exactly (the aggregated input data are the same values used to produce the
original published figures). Figures 2 and 3 reproduce the same overall
spatial/density pattern and the same summary statistics as the originals,
at the coarser resolution described above.

## Data sources

See `data/data_sources.csv`. In brief: CAMS, GEOS-CF, ERA5 and Microsoft
Aurora are public products with public access instructions. Ground-station
observations are restricted and not included.
