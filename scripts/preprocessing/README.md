# Preprocessing

Scripts demonstrating the quality-control and data-quality-check
methodology applied to station observations before model training, as a
distinct step after data acquisition (`../data acquisition/`).

| Script | What it does |
|---|---|
| `qc_filter_observations.R` | Removes physically-implausible pollutant values and censors/caps remaining extreme values, per the exact thresholds used in this study |
| `qa_check.R` | Read-only data-quality report: structure, date coverage, duplicate keys, observation sanity, missingness, predictor-observation correlation |
| `synthetic_example_observations.csv` | A small, fabricated test dataset -- NOT real monitoring data |

## Why a synthetic dataset

The real station observations these scripts operate on are restricted and
not included (see the top-level README). `synthetic_example_observations.csv`
is fabricated data designed to exercise every code path in both scripts
(a globally-implausible value, a value in the censoring range, a
country-specific threshold case, a duplicate row, a missing value, a
negative value) so you can confirm both scripts actually work, and see
their exact behavior, without any real or restricted data. Any "finding"
from running them against this file is meaningless by construction.

## What was consolidated or left out

- `qc_filter_observations.R` consolidates four near-identical per-pollutant
  scripts in the original codebase into one, parameterized by a small
  threshold table. The PM10-specific South Korea (KOR) exception is kept
  and documented in the script header -- it is a real, previously
  identified encoding issue in that subset, not something being hidden.
- `qa_check.R` is generalized to take any input file and observation
  column (the original was hardwired to four specific restricted
  filenames); the diagnostic logic itself is unchanged.
- A one-off, narrowly-scoped unit-sanity debug script
  (`_check_units.R` in the original codebase) is not included --
  `qa_check.R`'s missingness/sanity checks cover the same need more
  generally.

## Running

```
Rscript qc_filter_observations.R synthetic_example_observations.csv all
Rscript qa_check.R synthetic_example_observations.csv PM25_ug_m3
```

Substitute your own data (same required columns: `station_id`,
`country_iso3`, and the relevant pollutant/predictor columns) to apply
this to your own dataset.
