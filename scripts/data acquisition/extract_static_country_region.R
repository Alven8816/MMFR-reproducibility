# extract_static_country_region.R
#
# Assigns country, continent, GBD (Global Burden of Disease) super-region,
# and World Bank income group to a list of point coordinates, via a
# nearest-feature spatial join against public Natural Earth country
# polygons plus a public GBD-region lookup table (below).
#
# Adapted from the original static-feature build script for public
# release: this covers only the country/region assignment step, which is
# fully public-data-driven. The original script also propagated
# raster-derived land-cover, built-up-area and fire-proneness values from
# a pre-existing internal lookup table rather than recomputing them from
# source rasters, so that part is not reproducible from public inputs
# alone and is omitted here.
#
# Input:  a CSV with columns station_id, lat, lon (default: the bundled
#         example_locations.csv; substitute your own point list)
# Output: the same points with country_iso3, country_name, continent,
#         gbd_region, wb_income_group columns added

library(data.table)
library(sf)
library(rnaturalearth)

args <- commandArgs(trailingOnly = TRUE)
points_csv <- if (length(args) >= 1) args[1] else file.path(getwd(), "example_locations.csv")
out_csv    <- file.path(getwd(), "acquired_data", "static", "points_with_country_region.csv")
dir.create(dirname(out_csv), showWarnings = FALSE, recursive = TRUE)

pts <- fread(points_csv)
cat(sprintf("Loaded %d points from %s\n", nrow(pts), points_csv))

# ---------------------------------------------------------------------------
# GBD super-region lookup (public; matches GBD 2019 study region definitions)
# ---------------------------------------------------------------------------

gbd_lookup <- fread(text = "
country_iso3,gbd_region
AFG,South Asia
AGO,Sub-Saharan Africa
ALB,Central Europe Eastern Europe and Central Asia
ARE,North Africa and Middle East
ARG,Latin America and Caribbean
ARM,Central Europe Eastern Europe and Central Asia
AUS,Australasia
AUT,High-income
AZE,Central Europe Eastern Europe and Central Asia
BEL,High-income
BEN,Sub-Saharan Africa
BGD,South Asia
BGR,Central Europe Eastern Europe and Central Asia
BHR,North Africa and Middle East
BLR,Central Europe Eastern Europe and Central Asia
BLZ,Latin America and Caribbean
BMU,High-income
BOL,Latin America and Caribbean
BRA,Latin America and Caribbean
BRN,Southeast Asia East Asia and Oceania
BTN,South Asia
BWA,Sub-Saharan Africa
CAN,High-income
CHE,High-income
CHL,Latin America and Caribbean
CHN,Southeast Asia East Asia and Oceania
CMR,Sub-Saharan Africa
COD,Sub-Saharan Africa
COG,Sub-Saharan Africa
COL,Latin America and Caribbean
CRI,Latin America and Caribbean
CUB,Latin America and Caribbean
CYP,High-income
CZE,Central Europe Eastern Europe and Central Asia
DEU,High-income
DNK,High-income
DOM,Latin America and Caribbean
DZA,North Africa and Middle East
ECU,Latin America and Caribbean
EGY,North Africa and Middle East
ESP,High-income
EST,Central Europe Eastern Europe and Central Asia
ETH,Sub-Saharan Africa
FIN,High-income
FRA,High-income
GBR,High-income
GEO,Central Europe Eastern Europe and Central Asia
GHA,Sub-Saharan Africa
GRC,High-income
GTM,Latin America and Caribbean
HKG,Southeast Asia East Asia and Oceania
HND,Latin America and Caribbean
HRV,Central Europe Eastern Europe and Central Asia
HUN,Central Europe Eastern Europe and Central Asia
IDN,Southeast Asia East Asia and Oceania
IND,South Asia
IRL,High-income
IRN,North Africa and Middle East
IRQ,North Africa and Middle East
ISR,High-income
ITA,High-income
JAM,Latin America and Caribbean
JOR,North Africa and Middle East
JPN,High-income
KAZ,Central Europe Eastern Europe and Central Asia
KEN,Sub-Saharan Africa
KGZ,Central Europe Eastern Europe and Central Asia
KHM,Southeast Asia East Asia and Oceania
KOR,High-income
KWT,North Africa and Middle East
LAO,Southeast Asia East Asia and Oceania
LBN,North Africa and Middle East
LKA,South Asia
LTU,Central Europe Eastern Europe and Central Asia
LUX,High-income
LVA,Central Europe Eastern Europe and Central Asia
MAR,North Africa and Middle East
MDA,Central Europe Eastern Europe and Central Asia
MDG,Sub-Saharan Africa
MEX,Latin America and Caribbean
MKD,Central Europe Eastern Europe and Central Asia
MLI,Sub-Saharan Africa
MMR,Southeast Asia East Asia and Oceania
MNG,Southeast Asia East Asia and Oceania
MOZ,Sub-Saharan Africa
MRT,North Africa and Middle East
MUS,Sub-Saharan Africa
MWI,Sub-Saharan Africa
MYS,Southeast Asia East Asia and Oceania
NAM,Sub-Saharan Africa
NER,Sub-Saharan Africa
NGA,Sub-Saharan Africa
NIC,Latin America and Caribbean
NLD,High-income
NOR,High-income
NPL,South Asia
NZL,Australasia
OMN,North Africa and Middle East
PAK,South Asia
PAN,Latin America and Caribbean
PER,Latin America and Caribbean
PHL,Southeast Asia East Asia and Oceania
PNG,Southeast Asia East Asia and Oceania
POL,Central Europe Eastern Europe and Central Asia
PRT,High-income
PRY,Latin America and Caribbean
QAT,North Africa and Middle East
ROU,Central Europe Eastern Europe and Central Asia
RUS,Central Europe Eastern Europe and Central Asia
SAU,North Africa and Middle East
SDN,Sub-Saharan Africa
SEN,Sub-Saharan Africa
SGP,Southeast Asia East Asia and Oceania
SLV,Latin America and Caribbean
SRB,Central Europe Eastern Europe and Central Asia
SVK,Central Europe Eastern Europe and Central Asia
SVN,High-income
SWE,High-income
SWZ,Sub-Saharan Africa
SYR,North Africa and Middle East
TCD,Sub-Saharan Africa
THA,Southeast Asia East Asia and Oceania
TJK,Central Europe Eastern Europe and Central Asia
TKM,Central Europe Eastern Europe and Central Asia
TUN,North Africa and Middle East
TUR,Central Europe Eastern Europe and Central Asia
TWN,Southeast Asia East Asia and Oceania
TZA,Sub-Saharan Africa
UGA,Sub-Saharan Africa
UKR,Central Europe Eastern Europe and Central Asia
URY,Latin America and Caribbean
USA,High-income
UZB,Central Europe Eastern Europe and Central Asia
VEN,Latin America and Caribbean
VNM,Southeast Asia East Asia and Oceania
YEM,North Africa and Middle East
ZAF,Sub-Saharan Africa
ZMB,Sub-Saharan Africa
ZWE,Sub-Saharan Africa
BIH,Central Europe Eastern Europe and Central Asia
MNE,Central Europe Eastern Europe and Central Asia
PRK,Southeast Asia East Asia and Oceania
PSE,North Africa and Middle East
STP,Sub-Saharan Africa
ISL,High-income
MLT,High-income
GUM,High-income
PRI,High-income
VIR,High-income
MAF,High-income
")

recode_wb_income <- function(x) {
  fcase(
    grepl("High income",  x, ignore.case = TRUE), "HIC",
    grepl("Upper middle", x, ignore.case = TRUE), "UMIC",
    grepl("Lower middle", x, ignore.case = TRUE), "LMIC",
    grepl("Low income",   x, ignore.case = TRUE), "LIC",
    default = NA_character_
  )
}

# ---------------------------------------------------------------------------
# Spatial join against public Natural Earth country polygons
# ---------------------------------------------------------------------------

countries <- ne_countries(scale = "medium", returnclass = "sf")
countries <- countries[, c("iso_a3", "name", "continent", "income_grp")]
st_crs(countries) <- 4326

pts_sf <- st_as_sf(pts, coords = c("lon", "lat"), crs = 4326, remove = FALSE)
joined <- as.data.table(st_join(pts_sf, countries, join = st_nearest_feature))
joined[, geometry := NULL]

setnames(joined, "iso_a3", "country_iso3", skip_absent = TRUE)
setnames(joined, "name", "country_name", skip_absent = TRUE)
setnames(joined, "income_grp", "wb_income_raw", skip_absent = TRUE)
joined[, wb_income_group := recode_wb_income(wb_income_raw)]
joined[, wb_income_raw := NULL]

joined <- merge(joined, gbd_lookup, by = "country_iso3", all.x = TRUE)

fwrite(joined, out_csv)
cat(sprintf("\nSaved: %s (%d rows)\n", out_csv, nrow(joined)))
print(joined[, .(station_id, country_iso3, country_name, continent, gbd_region, wb_income_group)])
