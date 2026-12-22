#!/usr/bin/env python3
"""
extract_aurora_at_grid.py -- extract Microsoft Aurora PM2.5 forecasts at a
set of grid cells, aggregated to daily lead_day 1-5 values, for use as an
optional benchmark/ensemble input feature.

Aurora (https://github.com/microsoft/aurora) is a public atmospheric
foundation model; its weights and inference code are openly available.
This script does not run Aurora itself -- it assumes you have already
generated per-day forecast_<issue_date>.nc hindcast files (10 timesteps
at 12-hourly resolution, covering lead days 1-5.5) using Aurora's own
public inference code, and only handles snapping those outputs onto an
arbitrary 0.1-degree grid of interest.

Aurora's native grid is 0.4-deg, longitude in [0, 360). Each target
0.1-degree grid cell is snapped to its nearest Aurora grid point
(nearest-neighbour -- Aurora is the coarser grid, so this is the natural
choice). Each lead day's value is the mean of that day's two 12-hourly
steps.

Adapted for public release: paths are relative/configurable (no
usernames or internal server paths); the grid-cell CSV can be any public
0.1-degree land grid of interest, not a restricted station list.

Usage
-----
    python extract_aurora_at_grid.py --aurora-dir <dir of forecast_*.nc files> \\
        --grid-csv grid_cells.csv --out aurora_pm25_lookup.csv

grid_cells.csv must have columns: cell_lon_0.1, cell_lat_0.1
"""
import argparse
import glob
import re

import numpy as np
import pandas as pd
import xarray as xr


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--aurora-dir", required=True,
                        help="Directory containing forecast_YYYY-MM-DD.nc hindcast files")
    parser.add_argument("--grid-csv", required=True,
                        help="CSV with columns cell_lon_0.1, cell_lat_0.1")
    parser.add_argument("--out", default="aurora_pm25_lookup.csv")
    args = parser.parse_args()

    cells = pd.read_csv(args.grid_csv)
    print(f"grid cells: {len(cells)}")

    # Nearest Aurora grid point: lat step 0.4 from 90.0 down; lon step 0.4,
    # 0-360 convention (Aurora's native grid)
    lon_360 = np.where(cells["cell_lon_0.1"] < 0, cells["cell_lon_0.1"] + 360, cells["cell_lon_0.1"])
    aurora_lat = np.round(cells["cell_lat_0.1"].values / 0.4) * 0.4
    aurora_lon = np.round(lon_360 / 0.4) * 0.4
    aurora_lon = np.mod(aurora_lon, 360.0)

    files = sorted(glob.glob(f"{args.aurora_dir}/forecast_*.nc"))
    print(f"aurora files found: {len(files)}")

    all_rows = []
    for i, f in enumerate(files):
        m = re.search(r"(\d{4}-\d{2}-\d{2})", f)
        if not m:
            continue
        issue_date = m.group(1)
        ds = xr.open_dataset(f)
        lat_idx = xr.DataArray(aurora_lat, dims="cell")
        lon_idx = xr.DataArray(aurora_lon, dims="cell")
        sub = ds["pm2p5"].sel(lat=lat_idx, lon=lon_idx, method="nearest")  # (time, cell)
        vals = sub.values  # shape (10, n_cells)
        ds.close()

        for lead in range(1, 6):
            day_vals = vals[(lead - 1) * 2: (lead - 1) * 2 + 2, :].mean(axis=0)
            all_rows.append(pd.DataFrame({
                "cell_lon_0.1": cells["cell_lon_0.1"].values,
                "cell_lat_0.1": cells["cell_lat_0.1"].values,
                "issue_date": issue_date,
                "lead_day": lead,
                "aurora_pm25": day_vals,
            }))
        if (i + 1) % 20 == 0:
            print(f"  {i+1}/{len(files)} files processed")

    if not all_rows:
        print("No files processed -- nothing to write.")
        return

    out = pd.concat(all_rows, ignore_index=True)
    print(f"total rows: {len(out)}")
    out.to_csv(args.out, index=False)
    print(f"wrote {args.out}")


if __name__ == "__main__":
    main()
