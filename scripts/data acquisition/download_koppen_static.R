# download_koppen_static.R
#
# Download Koppen-Geiger climate classification (Beck et al. 2018) and
# aggregate to a 0.1-degree global grid for use as a static predictor.
# Fully public data; no restricted inputs or credentials required.
#
# Source: Beck HE et al. (2018) Present and future Koppen-Geiger climate
#         classification maps at 1-km resolution. Scientific Data 5, 180214.
#         https://doi.org/10.6084/m9.figshare.6396959

suppressMessages({
  library(terra)
  library(data.table)
  library(fst)
})

out_dir <- file.path(getwd(), "acquired_data", "static")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

zip_url  <- "https://ndownloader.figshare.com/files/12407516"
zip_file <- file.path(out_dir, "Beck_KG_V1.zip")
tif_file <- file.path(out_dir, "Beck_KG_V1_present_0p0083.tif")
out_csv  <- file.path(out_dir, "koppen_0p1deg.csv")
out_fst  <- file.path(out_dir, "koppen_0p1deg.fst")

# ---------------------------------------------------------------------------
# Step 1: Download (skip if zip or extracted tif already exists)
# ---------------------------------------------------------------------------
if (!file.exists(tif_file)) {
  if (!file.exists(zip_file)) {
    cat("Downloading Beck_KG_V1.zip (~71 MB) ...\n")
    options(timeout = 600)
    download.file(zip_url, destfile = zip_file, mode = "wb", quiet = FALSE)
  }
  cat("Extracting ...\n")
  unzip(zip_file, files = "Beck_KG_V1_present_0p0083.tif", exdir = out_dir)
} else {
  cat("Beck_KG_V1_present_0p0083.tif already present, skipping download/extract.\n")
}

# ---------------------------------------------------------------------------
# Step 2: Read the 1-km raster and aggregate to 0.1-degree
# Beck raster: WGS84, 1/120-deg resolution. 0.1 / (1/120) = 12 -> factor = 12.
# fun = "modal" assigns the dominant Koppen class in each 0.1-deg cell.
# ---------------------------------------------------------------------------
cat("\nReading 1-km raster ...\n")
r <- rast(tif_file)
cat(sprintf("  Resolution: %.6f deg | Dimensions: %d x %d\n", res(r)[1], nrow(r), ncol(r)))

cat("Aggregating to 0.1-deg (factor = 12, fun = modal) ... this may take a few minutes\n")
r_0p1 <- aggregate(r, fact = 12, fun = "modal", na.rm = TRUE)

# ---------------------------------------------------------------------------
# Step 3: Convert raster to a table of (lon, lat, koppen_code)
# ---------------------------------------------------------------------------
df <- as.data.frame(r_0p1, xy = TRUE)
setDT(df)
setnames(df, c("x", "y", names(df)[3L]), c("cell_lon_0.1", "cell_lat_0.1", "koppen_code"))
df <- df[!is.na(koppen_code) & koppen_code > 0L]
df[, cell_lon_0.1 := round(cell_lon_0.1, 2)]
df[, cell_lat_0.1 := round(cell_lat_0.1, 2)]
df[, koppen_code  := as.integer(koppen_code)]

# ---------------------------------------------------------------------------
# Step 4: Koppen code lookup (Beck et al. 2018 Table 1, codes 1-30)
# Broad zones: A=Tropical, B=Arid, C=Temperate, D=Continental, E=Polar
# ---------------------------------------------------------------------------
kg_lookup <- data.table(
  koppen_code   = 1:30,
  koppen_symbol = c("Af","Am","Aw",
                    "BWh","BWk","BSh","BSk",
                    "Csa","Csb","Csc","Cwa","Cwb","Cwc","Cfa","Cfb","Cfc",
                    "Dsa","Dsb","Dsc","Dsd","Dwa","Dwb","Dwc","Dwd",
                    "Dfa","Dfb","Dfc","Dfd",
                    "ET","EF"),
  koppen_zone   = c("A","A","A",
                    "B","B","B","B",
                    "C","C","C","C","C","C","C","C","C",
                    "D","D","D","D","D","D","D","D","D","D","D","D",
                    "E","E"),
  koppen_label  = c("Tropical","Tropical","Tropical",
                    "Arid","Arid","Arid","Arid",
                    "Temperate","Temperate","Temperate","Temperate","Temperate",
                    "Temperate","Temperate","Temperate","Temperate",
                    "Continental","Continental","Continental","Continental",
                    "Continental","Continental","Continental","Continental",
                    "Continental","Continental","Continental","Continental",
                    "Polar","Polar")
)
df <- kg_lookup[df, on = "koppen_code"]

# ---------------------------------------------------------------------------
# Step 5: Save outputs
# ---------------------------------------------------------------------------
cols <- c("cell_lon_0.1", "cell_lat_0.1", "koppen_code",
          "koppen_symbol", "koppen_zone", "koppen_label")
fwrite(df[, ..cols], out_csv)
write_fst(df[, ..cols], out_fst, compress = 80)

cat("\nDone.\n")
cat("  CSV:", out_csv, "\n")
cat("  FST:", out_fst, "\n")
print(df[, .N, by = .(koppen_zone, koppen_label)][order(koppen_zone)])
