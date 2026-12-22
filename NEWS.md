# wtw-data-prep2 2.0.0

### New features
- Added a sparse output format, set with `output_format = "sparse"` in
`setup.toml`, for scripted Where To Work workflows (e.g., prioritizr or
wtw-solve). It writes one sparse matrix per layer group, `layers.csv`,
`boundary.rds` and the planning units to the project's `wtw` folder, with the
same layers, names, values, goals and metadata as the standard format. With
`aoi_shp` empty or missing, it builds national inputs: step 02 is skipped and
every cell of NAT_DATA's `_1km/idx.tif` with data is a planning unit (#34).
- The pipeline can be run with a project settings file other than
`setup.toml`, given as its first command-line argument (e.g.,
`Rscript R/__pipeline__.R configs/national.toml`) (#45).
- Added a Docker image, `naturecons/wtw-data-prep`, that runs the whole
pipeline against a mounted project settings file. It is pushed to Docker Hub
for each release (`:2.0.0` and `:latest`) (#45).

### Minor changes and bug fixes
- Step 05 now stops with a clear error when every layer, or every theme
layer, has only zero or NA values in the AOI, instead of failing later or
building a project without themes (#40).
- Fixed step 05 writing the project files to a `WTW` folder instead of the
`wtw` folder that step 01 creates, which put them in a separate folder on
case-sensitive file systems (#43).
- `01a Extract Vector to Polygon` now only accepts Point layers with the
`count` unit. Point layers were previously accepted with any unit, and
MultiPoint layers, which were counted once per feature rather than once per
point, are no longer accepted (#44).
- Step 00 stops with a clear error if the project settings file is not found
(#45).

### Documentation
- Documented the output formats, how to change goals, project settings files,
the Docker image and how to run the tests in the README (#31, #34, #38, #45).

### Infrastructure changes
- The planning unit grid (step 02), national data extraction (step 03),
layer metadata (step 04) and the geodesic boundary matrix now use NCC's
constechr package (v0.6.0), replacing this repo's own functions. Step 00
installs it from GitHub if it is missing or older, so that run needs access
to github.com (#31, #34).
- Removed the gdalUtilities dependency (#31).
- Package versions are now pinned with renv (`renv.lock`) (#38).
- Added tests for the R pipeline (`tests/testthat`), run by GitHub Actions on
Windows, and for the ArcGIS toolbox (`wtw-utils/tests`), run by hand in
ArcGIS Pro (#31, #38).

# wtw-data-prep2 1.0.0

First release.
