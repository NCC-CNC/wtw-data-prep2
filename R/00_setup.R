#' Setup WTW Project
#' 
#' Installs any missing R packages required by the WTW project, including
#' constechr from GitHub (https://github.com/NCC-CNC/constechr), reads in
#' `setup.toml`, and stores user-specific paths and configuration settings
#' in memory.
#'
#' `[local]` `output_format` chooses the pipeline's output:
#' - `"standard"` (the default when it is missing): the web WTW project
#'   (per-layer tifs, then `attribute.csv.gz`, `spatial.tif`, boundary and
#'   configuration). Needs an AOI (`aoi_shp`).
#' - `"sparse"`: sparse matrix inputs for scripted WTW workflows (one sparse
#'   matrix per layer group, `layers.csv`, boundary and
#'   planning units, in the project's `wtw` folder). With an AOI, or
#'   national with `aoi_shp` empty or missing (every cell of NAT_DATA's
#'   `_1km/idx.tif` with data is a planning unit).
#'
#' @param settings Character. Path to the project settings file, relative to
#'   the working directory or absolute. Defaults to `"setup.toml"`.
#'
#' @return A list with two elements.
#' "paths" capture directories specified in the setup.toml under "local",
#' with `output_format` set to `"standard"` and `aoi_shp` to `""` where
#' missing.
#' "wtw" captures WTW-specific settings specified in the setup.toml under "wtw".
#' 
#' -----------------------------------------------------------------------------

setup <- function(settings = "setup.toml") {
  
  required_pkgs <- c(
    "assertthat",
    "data.table",
    "dplyr",
    "glue",
    "prioritizr",
    "RcppTOML",
    "RColorBrewer",
    "readr",
    "readxl",
    "R6",
    "sf",
    "stringi",
    "stringr",
    "terra",
    "tibble",
    "uuid",
    "viridisLite", 
    "yaml"
  )
  
  # Install missing packages
  for (pkg in required_pkgs) {
    if (!requireNamespace(pkg, quietly = TRUE)) {
      message(sprintf("Installing %s...", pkg))
      install.packages(pkg, repos = "https://cloud.r-project.org")
    }
  }

  # Install the constechr release the pipeline is tested with if it's missing
  # or older (keep the tag and version here in step with DESCRIPTION).
  # Check its version without loading it, and unload it before installing:
  # reinstalling a loaded package corrupts it for the rest of the R session
  constechr_ok <- tryCatch(
    utils::packageVersion("constechr") >= "0.6.0",
    error = function(e) FALSE
  )
  if (!constechr_ok) {
    if ("constechr" %in% loadedNamespaces()) unloadNamespace("constechr")
    if (!requireNamespace("remotes", quietly = TRUE)) {
      install.packages("remotes", repos = "https://cloud.r-project.org")
    }
    message("Installing constechr...")
    remotes::install_github("NCC-CNC/constechr@v0.6.0", upgrade = "never")
  }

  # Read-in the project settings file and return configs
  if (!file.exists(settings)) {
    stop("Project settings file not found: ", settings, call. = FALSE)
  }
  configs <- RcppTOML::parseTOML(settings)
  paths <- check_output_format(configs$local)

  return(
    list(
      paths = paths,
      wtw = configs$wtw
    )
  )
}

#' Check the output format settings of setup.toml
#'
#' @param paths The `[local]` table of setup.toml, as a list.
#'
#' @return `paths`, with `output_format` set to `"standard"` and `aoi_shp` to
#' `""` where missing. Stops if `output_format` is not `"standard"` or
#' `"sparse"`, or is `"standard"` without an AOI: the standard format's dense
#' attribute table can't be built nationally (about 0.7 to 1.7 TB).
check_output_format <- function(paths) {
  formats <- c("standard", "sparse")
  if (is.null(paths$output_format)) paths$output_format <- "standard"
  if (is.null(paths$aoi_shp)) paths$aoi_shp <- ""
  if (!is.character(paths$output_format) ||
      length(paths$output_format) != 1 ||
      !paths$output_format %in% formats) {
    stop(
      "setup.toml [local] output_format must be \"standard\" or \"sparse\", ",
      "not ", deparse(paths$output_format), ".",
      call. = FALSE
    )
  }
  if (paths$output_format == "standard" && !has_aoi(paths)) {
    stop(
      "setup.toml [local] aoi_shp is empty: the standard output format needs ",
      "an AOI. Set output_format = \"sparse\" for national sparse inputs.",
      call. = FALSE
    )
  }
  paths
}

#' Whether setup.toml names an AOI
#'
#' @param paths The `[local]` table of setup.toml, as a list.
#'
#' @return `TRUE` if `aoi_shp` is a non-empty string; `FALSE` for a national
#' run (sparse format only).
has_aoi <- function(paths) {
  is.character(paths$aoi_shp) && length(paths$aoi_shp) == 1 &&
    nzchar(trimws(paths$aoi_shp))
}
