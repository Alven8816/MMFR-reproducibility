"""
acquire_cams_gfs_at_points.py

Demonstrates how CAMS (Copernicus Atmosphere Monitoring Service) and GFS
(NOAA Global Forecast System) predictor variables were acquired and
extracted at point (station) coordinates for this study.

Adapted from the original production script for public release:
  - All absolute/internal paths replaced with paths relative to this
    repository.
  - The point list defaults to the bundled example_locations.csv (10
    example world-city coordinates for demonstration) instead of the
    restricted monitoring-station location list used in the actual
    study. Pass --points your_file.csv (columns: station_id, lat, lon)
    to run this against your own point list.
  - Station-local-time conversion and country/elevation enrichment
    (which the original pipeline added via auxiliary reference tables
    not included here) are skipped; timestamps are kept in UTC. Add
    your own timezone/elevation lookup if you need those.
  - No credentials are embedded. CDS (Copernicus Climate/Atmosphere Data
    Store) credentials are read only from environment variables.

Requires a free CDS account and API credentials:
  https://ads.atmosphere.copernicus.eu/  (register, then find your API
  key on your user profile page)

Set credentials via environment variables before running:
    export CDS_API_URL="https://ads.atmosphere.copernicus.eu/api"
    export CDS_API_KEY="<your key>"

Usage
-----
    python acquire_cams_gfs_at_points.py --start 2026-01-01 --end 2026-01-02
    python acquire_cams_gfs_at_points.py --points my_points.csv

Pipeline per date
-----------------
Download CAMS zip / GFS grib2 for the date
        |
Extract hourly values at point lat/lon via xarray nearest-neighbour
        |
Average to daily (UTC) per point
        |
Merge CAMS + GFS at point level
        |
Unit conversions + temporal/cyclic features
        |
point_features_<date>.feather
"""

import os
import sys
import time
import logging
import zipfile
import argparse
from datetime import datetime, timedelta
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import boto3
import botocore
from botocore import UNSIGNED
from botocore.config import Config
from botocore.exceptions import ReadTimeoutError, EndpointConnectionError

import numpy as np
import pandas as pd
import xarray as xr
import cfgrib
import cdsapi

# ---------------------------------------------------------------------------
# Paths (all relative to this script's location)
# ---------------------------------------------------------------------------

SCRIPT_DIR = Path(__file__).parent.resolve()
DATA_DIR   = SCRIPT_DIR / "acquired_data"
CAMS_POOL_DIR = DATA_DIR / "raw" / "_cams_pool"

DEFAULT_POINTS_CSV = SCRIPT_DIR / "example_locations.csv"

LOG_DIR = DATA_DIR / "logs"

logger = logging.getLogger("AcquireCamsGfs")

# ---------------------------------------------------------------------------
# CDS API credentials -- environment variables only, nothing embedded
# ---------------------------------------------------------------------------

def _make_cds_client():
    url = os.getenv("CDS_API_URL")
    key = os.getenv("CDS_API_KEY")
    if url and key:
        logger.info("CDS credentials loaded from environment variables")
        return cdsapi.Client(url=url, key=key)
    logger.warning(
        "CDS_API_URL / CDS_API_KEY not set -- falling back to cdsapi's "
        "default discovery (~/.cdsapirc)"
    )
    return cdsapi.Client()

# ---------------------------------------------------------------------------
# CAMS download
# ---------------------------------------------------------------------------

CAMS_VARIABLES = {
    "particulate_matter_2.5um":          "pm2p5",
    "particulate_matter_10um":           "pm10",
    "surface_pressure":                  "sp",
    "total_aerosol_optical_depth_550nm": "aod550",
    "total_column_nitrogen_dioxide":     "tcno2",
    "total_column_ozone":                "gtco3",
    "ozone":                             "go3",
    "nitrogen_dioxide":                  "no2",
}


def download_cams_date(date_str, client, num_forecast_days=4, cams_threads=5):
    """3-day lookback + current day + num_forecast_days ahead, 8 variables."""
    raw_dir = DATA_DIR / "raw" / date_str / "CAMS"
    raw_dir.mkdir(parents=True, exist_ok=True)

    start_date = datetime.strptime(date_str, "%Y-%m-%d")
    dates_and_leadtimes = [
        (start_date - timedelta(days=3), list(range(0, 24))),
        (start_date - timedelta(days=2), list(range(0, 24))),
        (start_date - timedelta(days=1), list(range(0, 24))),
        (start_date,                     list(range(0, 24))),
    ]
    for i in range(1, num_forecast_days + 1):
        dates_and_leadtimes.append((start_date, list(range(i * 24, (i + 1) * 24))))

    def _download(dl_date_str, leadtime_hours, variable):
        var_dir = raw_dir / variable
        var_dir.mkdir(parents=True, exist_ok=True)
        fname = (
            f"download_{dl_date_str.replace('-', '_')}"
            f"_leadtime_{leadtime_hours[0]}-{leadtime_hours[-1]}.zip"
        )
        fpath = var_dir / fname
        if fpath.exists():
            return

        pool_path = CAMS_POOL_DIR / variable / fname
        pool_path.parent.mkdir(parents=True, exist_ok=True)
        if not pool_path.exists():
            import random
            tmp = pool_path.with_name(pool_path.name + f".{os.getpid()}.tmp")
            time.sleep(random.uniform(0, 3))   # jitter: spread initial burst
            n_attempts = 6
            for attempt in range(n_attempts):
                try:
                    client.retrieve(
                        "cams-global-atmospheric-composition-forecasts",
                        {
                            "pressure_level": ["1000"],
                            "date": f"{dl_date_str}/{dl_date_str}",
                            "time": ["00:00"],
                            "leadtime_hour": [str(h) for h in leadtime_hours],
                            "type": ["forecast"],
                            "data_format": "netcdf_zip",
                            "variable": [variable],
                            "area": [84, -180, -56, 180],
                        },
                    ).download(str(tmp))
                    tmp.rename(pool_path)
                    logger.info(f"CAMS downloaded: {fname}")
                    break
                except Exception as exc:
                    tmp.unlink(missing_ok=True)
                    if attempt < n_attempts - 1:
                        wait = min(30 * (2 ** attempt), 480)
                        logger.warning(f"CAMS retry {attempt+1}/{n_attempts} in {wait}s: {exc}")
                        time.sleep(wait)
                    else:
                        logger.error(f"CAMS download failed after {n_attempts} attempts: {exc}")
                        return

        try:
            os.link(pool_path, fpath)
        except OSError:
            import shutil
            shutil.copy2(pool_path, fpath)

    with ThreadPoolExecutor(max_workers=cams_threads) as pool:
        futures = []
        for dl_date, lts in dates_and_leadtimes:
            dl_date_str = dl_date.strftime("%Y-%m-%d")
            for variable in CAMS_VARIABLES:
                futures.append(pool.submit(_download, dl_date_str, lts, variable))
        for fut in as_completed(futures):
            try:
                fut.result()
            except Exception as exc:
                logger.error(f"CAMS thread error [{date_str}]: {exc}")

# ---------------------------------------------------------------------------
# GFS download (public, unauthenticated NOAA S3 bucket)
# ---------------------------------------------------------------------------

GFS_LAYERS  = ["t2m", "tmax", "tmin", "r2", "u10", "v10", "prate", "sp"]
GFS_COLUMNS = ["latitude", "longitude", "u10", "v10", "t2m", "tmax", "tmin",
               "r2", "sp", "prate", "time", "forecast_hour"]
GFS_BUCKET  = "noaa-gfs-bdp-pds"


def _download_gfs_hour(hour, date_str, gfs_dir):
    date_nodash = date_str.replace("-", "")
    out_feather = gfs_dir / f"gfs_data_{date_nodash}_hour{hour}.feather"
    if out_feather.exists():
        return

    base_key = f"gfs.{date_nodash}/00/atmos/gfs.t00z.pgrb2.0p25.f"
    file_key  = f"{base_key}{str(hour).zfill(3)}"
    tmp_grib  = gfs_dir / f"_tmp_{date_nodash}_f{hour:03d}.grib2"

    for attempt in range(3):
        try:
            s3 = boto3.client("s3", config=Config(signature_version=UNSIGNED))
            obj = s3.get_object(Bucket=GFS_BUCKET, Key=file_key)
            tmp_grib.write_bytes(obj["Body"].read())

            ds_list = cfgrib.open_datasets(str(tmp_grib),
                                           filter_by_keys={"typeOfLevel": "heightAboveGround"})
            ds_merged = xr.merge(ds_list, compat="override")
            available = [v for v in ds_merged.data_vars if v in GFS_LAYERS]
            df = ds_merged[available].to_dataframe().reset_index()
            df["time"] = pd.to_datetime(df["valid_time"])
            df["forecast_hour"] = hour

            keep = [c for c in GFS_COLUMNS if c in df.columns]
            df[keep].to_feather(str(out_feather))
            return
        except (ReadTimeoutError, EndpointConnectionError,
                botocore.exceptions.ClientError) as exc:
            logger.warning(f"GFS attempt {attempt+1}/3 failed [{date_str} f{hour:03d}]: {exc}")
            time.sleep(5)
        except Exception as exc:
            logger.error(f"GFS unexpected error [{date_str} f{hour:03d}]: {exc}")
            return
        finally:
            if tmp_grib.exists():
                tmp_grib.unlink(missing_ok=True)
            for idx in gfs_dir.glob(f"{tmp_grib.name}*.idx"):
                idx.unlink(missing_ok=True)
    logger.error(f"GFS giving up [{date_str} f{hour:03d}] after 3 attempts")


def download_gfs_date(date_str, num_forecast_days=4):
    gfs_dir = DATA_DIR / "raw" / date_str / "GFS"
    gfs_dir.mkdir(parents=True, exist_ok=True)
    hours = list(range(6, (num_forecast_days + 2) * 24 + 1, 6))

    with ThreadPoolExecutor(max_workers=10) as pool:
        futures = {pool.submit(_download_gfs_hour, h, date_str, gfs_dir): h for h in hours}
        for fut in as_completed(futures):
            try:
                fut.result()
            except Exception as exc:
                logger.error(f"GFS thread error [{date_str}]: {exc}")

# ---------------------------------------------------------------------------
# Point helpers
# ---------------------------------------------------------------------------

def load_points(points_csv):
    df = pd.read_csv(str(points_csv))
    pts = df[["station_id", "lat", "lon"]].dropna().drop_duplicates().reset_index(drop=True)
    logger.info(f"Loaded {len(pts)} points from {points_csv}")
    return pts


def _extract_nc(zip_path):
    extract_dir = zip_path.parent / "extracted" / zip_path.stem
    extract_dir.mkdir(parents=True, exist_ok=True)
    nc_files = list(extract_dir.glob("*.nc"))
    if not nc_files:
        try:
            with zipfile.ZipFile(zip_path, "r") as zf:
                zf.extractall(extract_dir)
        except Exception as exc:
            logger.error(f"Zip extract failed [{zip_path}]: {exc}")
            return None
        nc_files = list(extract_dir.glob("*.nc"))
    return nc_files[0] if nc_files else None

# ---------------------------------------------------------------------------
# CAMS point extraction
# ---------------------------------------------------------------------------

def extract_cams_point_daily(date_str, points):
    """Nearest-neighbour extraction of CAMS values at each point, daily (UTC) mean."""
    raw_dir = DATA_DIR / "raw" / date_str / "CAMS"
    pt_ids  = points["station_id"].values
    pt_lats = points["lat"].values
    pt_lons = points["lon"].values

    all_var_daily = []
    for var_long, short in CAMS_VARIABLES.items():
        var_dir   = raw_dir / var_long
        zip_files = list(var_dir.glob("*.zip")) if var_dir.exists() else []
        if not zip_files:
            logger.warning(f"No CAMS zips for {var_long} [{date_str}]")
            continue

        all_rows = []
        for zf in zip_files:
            nc_path = _extract_nc(zf)
            if nc_path is None:
                continue
            try:
                ds_raw = xr.open_dataset(str(nc_path), engine="netcdf4", decode_cf=False)
                for vn in ds_raw.variables.values():
                    vn.attrs.pop("dtype", None)
                ds = xr.decode_cf(ds_raw).squeeze()
            except Exception:
                try:
                    ds = xr.open_dataset(str(nc_path), engine="netcdf4").squeeze()
                except Exception as exc:
                    logger.error(f"Cannot open {nc_path}: {exc}")
                    continue

            data_vars = list(ds.data_vars.keys())
            if not data_vars:
                continue
            data_var = var_long if var_long in data_vars else data_vars[0]

            lats_da = xr.DataArray(pt_lats, dims="point", coords={"point": pt_ids})
            lons_da = xr.DataArray(pt_lons, dims="point", coords={"point": pt_ids})
            try:
                extracted = ds[data_var].sel(latitude=lats_da, longitude=lons_da, method="nearest")
            except Exception as exc:
                logger.error(f"xarray sel failed for {nc_path}: {exc}")
                continue

            df = extracted.to_dataframe(name=short).reset_index()
            for tcol in ("valid_time", "time", "forecast_time"):
                if tcol in df.columns:
                    if tcol != "valid_time":
                        df.rename(columns={tcol: "valid_time"}, inplace=True)
                    break
            else:
                continue

            df["valid_time"] = pd.to_datetime(df["valid_time"])
            df["utc_date"] = df["valid_time"].dt.date
            all_rows.append(df[["point", "utc_date", short]])

        if not all_rows:
            continue

        daily = (
            pd.concat(all_rows, ignore_index=True)
            .groupby(["point", "utc_date"])[short]
            .mean()
            .reset_index()
            .rename(columns={"point": "station_id"})
        )
        all_var_daily.append(daily)

    if not all_var_daily:
        logger.error(f"No CAMS point data produced for {date_str}")
        return None

    combined = all_var_daily[0]
    for df in all_var_daily[1:]:
        combined = combined.merge(df, on=["station_id", "utc_date"], how="outer")
    return combined.reset_index(drop=True)

# ---------------------------------------------------------------------------
# GFS point extraction
# ---------------------------------------------------------------------------

def extract_gfs_point_daily(date_str, points):
    """Nearest 0.25-deg GFS grid point per point, daily (UTC) mean."""
    import glob as glob_mod
    date_nodash = date_str.replace("-", "")
    gfs_dir  = DATA_DIR / "raw" / date_str / "GFS"
    feathers = glob_mod.glob(str(gfs_dir / f"gfs_data_{date_nodash}_hour*.feather"))
    if not feathers:
        logger.error(f"No GFS feather files found for {date_str}")
        return None

    pts = points.copy()
    pts["lat_r"] = ((pts["lat"] / 0.25).round() * 0.25).round(2)
    pts["lon_r"] = ((pts["lon"] / 0.25).round() * 0.25).round(2)

    all_hours = []
    for fpath in feathers:
        df = pd.read_feather(fpath)
        df["latitude"]  = df["latitude"].round(2)
        df["longitude"] = np.where(df["longitude"] > 180, df["longitude"] - 360, df["longitude"]).round(2)

        pt_hour = pts.merge(df, left_on=["lat_r", "lon_r"], right_on=["latitude", "longitude"], how="inner")
        if pt_hour.empty:
            continue
        pt_hour["utc_time"] = pd.to_datetime(pt_hour["time"])
        pt_hour["utc_date"] = pt_hour["utc_time"].dt.date
        all_hours.append(pt_hour)

    if not all_hours:
        logger.error(f"GFS point extraction produced no rows for {date_str}")
        return None

    combined = pd.concat(all_hours, ignore_index=True)
    numeric_cols = combined.select_dtypes(include="number").columns.difference(
        ["forecast_hour", "lat_r", "lon_r", "latitude", "longitude", "lat", "lon"]
    )
    daily = combined.groupby(["station_id", "utc_date"])[list(numeric_cols)].mean().reset_index()
    if "sp" in daily.columns:
        daily = daily.rename(columns={"sp": "sp_gfs"})
    return daily

# ---------------------------------------------------------------------------
# Feature engineering (unit conversions + cyclic encodings only -- no
# forecasting-system-specific derived features)
# ---------------------------------------------------------------------------

def feature_engineering(date_str, df):
    df["utc_date"] = pd.to_datetime(df["utc_date"])
    df = df.assign(
        particulate_matter_d_less_than_25_um_surface=(df.get("pm2p5", np.nan) * 1e9).round(3),
        particulate_matter_d_less_than_10_um_surface=(df.get("pm10", np.nan) * 1e9).round(3),
        total_aerosol_optical_depth_at_550nm_surface=(df.get("aod550", np.nan) * 1e9).round(3),
        total_column_nitrogen_dioxide_surface=(df.get("tcno2", np.nan) * 1e9).round(3),
        gems_total_column_ozone_surface=(df.get("gtco3", np.nan) * 1e9).round(3),
        temp_C=(df.get("t2m", np.nan) - 273.15).round(3),
        pressure_hp=(df.get("sp", np.nan) / 10).round(3),
        relative_humidity=df.get("r2", np.nan),
        wind_u=df.get("u10", np.nan),
        wind_v=df.get("v10", np.nan),
        precipitation_mm=df.get("prate", np.nan) * 86400,
    )
    df["month"] = df["utc_date"].dt.month
    df["day"]   = df["utc_date"].dt.day
    df["dow"]   = df["utc_date"].dt.weekday + 1
    df["month_sin"] = np.sin(2 * np.pi * df["month"] / 12).round(3)
    df["month_cos"] = np.cos(2 * np.pi * df["month"] / 12).round(3)
    df["day_of_week_sin"] = np.sin(2 * np.pi * df["dow"] / 7).round(3)
    df["day_of_week_cos"] = np.cos(2 * np.pi * df["dow"] / 7).round(3)
    df["issue_date"] = pd.to_datetime(date_str)
    df["leading_date"] = df["utc_date"]
    return df

# ---------------------------------------------------------------------------
# Per-date pipeline
# ---------------------------------------------------------------------------

def process_date(date_str, cds_client, points, num_forecast_days=4, cams_threads=5):
    out_dir = DATA_DIR / "processing" / date_str
    out_dir.mkdir(parents=True, exist_ok=True)
    out_feather = out_dir / f"point_features_{date_str}.feather"
    if out_feather.exists():
        logger.info(f"SKIP {date_str} -- already exists")
        return True

    logger.info(f"=== START {date_str} ===")
    download_cams_date(date_str, cds_client, num_forecast_days, cams_threads)
    download_gfs_date(date_str, num_forecast_days)

    df_cams = extract_cams_point_daily(date_str, points)
    if df_cams is None:
        return False
    df_gfs = extract_gfs_point_daily(date_str, points)
    if df_gfs is None:
        return False

    merged = df_cams.merge(df_gfs, on=["station_id", "utc_date"], how="inner")
    if merged.empty:
        logger.error(f"Merge empty [{date_str}]")
        return False

    result = feature_engineering(date_str, merged)
    result.to_feather(str(out_feather))
    logger.info(f"=== DONE {date_str}: {len(result)} rows -> {out_feather} ===")
    return True

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description="Acquire CAMS + GFS predictor variables at point coordinates")
    parser.add_argument("--start", required=True, help="Start date YYYY-MM-DD")
    parser.add_argument("--end",   required=True, help="End date YYYY-MM-DD")
    parser.add_argument("--points", default=str(DEFAULT_POINTS_CSV),
                        help="CSV with columns station_id,lat,lon (default: bundled example_locations.csv)")
    parser.add_argument("--num-forecast-days", default=4, type=int)
    args = parser.parse_args()

    LOG_DIR.mkdir(parents=True, exist_ok=True)
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s [%(levelname)s]: %(message)s",
        handlers=[logging.FileHandler(LOG_DIR / "acquire.log"), logging.StreamHandler(sys.stdout)],
    )

    points = load_points(args.points)
    cds_client = _make_cds_client()

    d = datetime.strptime(args.start, "%Y-%m-%d").date()
    end_d = datetime.strptime(args.end, "%Y-%m-%d").date()
    failed = []
    while d <= end_d:
        date_str = d.strftime("%Y-%m-%d")
        if not process_date(date_str, cds_client, points, args.num_forecast_days):
            failed.append(date_str)
        d += timedelta(days=1)

    if failed:
        logger.warning(f"Failed dates: {', '.join(failed)}")


if __name__ == "__main__":
    main()
