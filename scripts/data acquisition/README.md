# Data acquisition and preprocessing

Scripts demonstrating how predictor variables were acquired and assembled
for this study: atmospheric composition and meteorological forecasts
(CAMS, GFS), a benchmark forecast product (Aurora), and static
geographic/climate features (country/region, Koppen climate zone).

This covers variable **collection**, not the proprietary MMFR forecasting
model itself (training, bias correction, tiered architecture), which is
not part of this public repository.

## What's included and why

| Script | What it does | Public-data runnable? |
|---|---|---|
| `acquire_cams_gfs_at_points.py` | Downloads CAMS (via CDS API) and GFS (via public NOAA S3) forecasts and extracts values at point coordinates | **Yes**, with your own free CDS account |
| `combine_point_features.R` | Combines the per-date outputs of the script above into one dataset | **Yes** |
| `download_koppen_static.R` | Downloads the public Beck et al. (2018) Koppen-Geiger climate classification and aggregates to a 0.1-degree grid | **Yes**, fully self-contained |
| `extract_static_country_region.R` | Assigns country/continent/GBD region/World Bank income group to a point list via public Natural Earth data | **Yes** |
| `extract_aurora_at_grid.py` | Snaps pre-generated Microsoft Aurora forecast output onto an arbitrary grid | Yes, if you supply your own Aurora hindcast output (see script header) |
| `example_locations.csv` | 10 example world-city coordinates for demonstration | n/a (not real monitoring stations) |

## What's deliberately excluded

- **Restricted station observation data**: the actual monitoring-station
  location list and pollutant concentration observations used in the
  study are not included (data-sharing restrictions). All scripts here
  default to, or accept, `example_locations.csv` or your own point list
  instead.
- **Station-local-time conversion and country/elevation enrichment**: the
  original pipeline added these via auxiliary reference tables (station
  timezone lookup, point-to-country/elevation lookup) that are not
  included here; timestamps are kept in UTC in this version.
- **Raster-derived land-cover / built-up-area / fire-proneness static
  features**: in the original pipeline these were propagated from a
  pre-existing internal lookup table rather than recomputed from source
  rasters each time, so that step is not meaningfully reproducible from
  public inputs alone and is omitted.
- **Bespoke engineered features** (e.g. a stagnation index combining
  wind/pressure/precipitation, hemisphere-aware season encoding): these
  are feature-engineering choices specific to the forecasting model, not
  data acquisition, and are out of scope for the same reason the model
  itself is excluded.
- **Credentials**: no API keys, tokens, or passwords are embedded
  anywhere. CDS credentials are read only from environment variables
  (see below). No internal usernames, server paths, or internal project
  paths are referenced.

## Running

Requires Python 3 (boto3, botocore, numpy, pandas, xarray, cfgrib, cdsapi)
and R (arrow, dplyr, data.table, sf, rnaturalearth, terra, fst).

1. Register for a free CDS account and get your API key:
   https://ads.atmosphere.copernicus.eu/
2. Set credentials as environment variables (never commit these):
   ```
   export CDS_API_URL="https://ads.atmosphere.copernicus.eu/api"
   export CDS_API_KEY="<your key>"
   ```
3. From this directory:
   ```
   python acquire_cams_gfs_at_points.py --start 2026-01-01 --end 2026-01-02
   Rscript combine_point_features.R
   Rscript download_koppen_static.R
   Rscript extract_static_country_region.R
   ```

These scripts are not wired into the top-level `reproduce_results.R` --
that script only regenerates the manuscript's figures from the bundled
aggregated data and needs no network access or credentials. This section
is a separate, optional demonstration of the data-acquisition
methodology, and requires internet access and your own CDS account to
run.
