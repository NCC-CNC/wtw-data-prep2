#' Builds a Complete WTW Project: __pipeline__.R
#'
#' This script automates the process of creating a WTW project
#' from start to finish. It performs the following steps:
#'
#' 00. Sets up the environment and loads required packages.
#' 01. Initializes the project folder structure.
#' 02. Transforms the Area of Interest (AOI) shapefile into a 1km grid.
#' 03. Extracts 1km national datasets and aligns them to the project grid.
#' 04. Builds WTW project metadata.
#' 05. Constructs the final WTW project files:
#'     - configuration.yaml
#'     - spatial.tif
#'     - attribute.csv.gz
#'     - boundary.csv.gz
#'
#' `setup.toml` `[local]` `output_format` chooses the output:
#' - `"standard"` (the default): the web WTW project, as above. Needs an AOI.
#' - `"sparse"`: sparse matrix inputs for scripted WTW workflows, with the
#'   same layers, names, values, goals and metadata as the standard format.
#'   Step 03 writes one sparse matrix per layer group to `rij/` instead of
#'   TIFs, and step 05 writes the final matrices, `layers.csv`,
#'   `boundary.rds` and the planning units to the `wtw` folder instead of the
#'   four WTW project files. With `aoi_shp = ""`, the inputs are national:
#'   step 02 is skipped and every cell of NAT_DATA's `_1km/idx.tif` with data
#'   is a planning unit.
#'
#' The project settings file is `setup.toml` in the working directory, or the
#' path given as the first command-line argument, for example
#' `Rscript R/__pipeline__.R configs/national.toml`.
#'
#' @note Ensure that your `setup.toml` `[local]` and `[wtw]` paths are correctly
#' set, and that the WTW project directory is initialized with your `aoi.shp`
#' copied over.
#'
#' This script is intended to be run from an `.Rproj` file that has access to
#' the scripts in your WTW project's `R/` directory.
#'
#' Follow the Where To Work Data Prep User Guide for detailed instructions.
#'
#' Author: Dan Wismer, Data Specialist, Data and Analytics, IT
#' -----------------------------------------------------------------------------

# Start timer
start_time <- Sys.time()

# 00 Set up
source("R/00_setup.R")
print("00 Setup ...")
# Project settings file: the first command-line argument, or setup.toml
# (always the latter when sourced, for example in RStudio)
args <- commandArgs(trailingOnly = TRUE)
settings <- if (length(args) > 0) args[[1]] else "setup.toml"
print(paste0("Project settings: ", settings))
configs <- setup(settings = settings)
terra::gdalCache(size = 8000) # Set GDAL cache size to 8GB
prep_paths <- configs$paths
wtw <- configs$wtw
output_format <- prep_paths$output_format
national <- !has_aoi(prep_paths)
print(paste0(
  "Output format: ", output_format, if (national) " (national, no AOI)"
))

# 01 Initialize project folder ----
source("R/01_init_project_folder.R")
print("01 Intalizing project folder ...")
init_project_folder(
  project_dir = prep_paths$project_dir,
  output_format = output_format
)

# 02 Build 1km grid ----
source("R/02_aoi_to_1km_grid.R")
if (national) {
  print("02 Skipped: no AOI, the planning units are national")
} else {
  print("02 Transforming AOI to 1km grid...")
  aoi_to_grid(
    natdata_dir = prep_paths$natdata_dir,
    project_dir = prep_paths$project_dir,
    aoi_shp = prep_paths$aoi_shp
  )
}

# 03 Pull 1km datasets ----
source("R/03_natdata.R")
print("03 Extracting 1km National data...")
natdata(
  natdata_dir = prep_paths$natdata_dir,
  project_dir = prep_paths$project_dir,
  output_format = output_format,
  national = national
)

# 04 Build WTW project metadata ----
source("R/04_metadata.R")
print("04 Building Metadata...")
create_wtw_metadata(
  natdata_dir = prep_paths$natdata_dir,
  project_dir = prep_paths$project_dir,
  output_format = output_format
)

# 05 Build WTW project ----
source("R/05_wtw.R")
if (output_format == "sparse") {
  print("05 Building sparse WTW inputs...")
  build_wtw_sparse(
    project_dir = prep_paths$project_dir,
    wtw_metadata = prep_paths$wtw_metadata
  )
} else {
  print("05 Building WTW project...")
  build_wtw_project(
    project_dir = prep_paths$project_dir,
    punits = prep_paths$punits,
    wtw_metadata = prep_paths$wtw_metadata,
    author = wtw$author,
    email = wtw$email,
    groups = wtw$groups,
    project_name = wtw$project_name,
    file_name = wtw$file_name
  )
}

# End timer
end_time <- Sys.time()
end_time - start_time
