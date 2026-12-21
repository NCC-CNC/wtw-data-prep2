#' Export National Data that intersects Planning Units
#'
#' Reads the NAT_DATA catalogue (`WTW_NAT_PREP_METADATA.csv`) and, for each
#' active dataset, "clips" it to the planning units.
#'
#' - Standard format: writes each layer as a TIF to the WTW project's `tifs`
#'   folder, and the aligned planning units to `aoi/pu_1km_align.tif`, using
#'   [constechr::extract_wtw_natdata()].
#' - Sparse format: writes one sparse matrix (layers x planning units) per
#'   layer group to the project's `rij` folder, with `rij/layers.csv` and the
#'   planning units, using [constechr::extract_wtw_natdata_sparse()]. Values
#'   are converted to each layer's catalogue data type, exactly as the
#'   standard format's TIFs store them. Without an AOI (`national = TRUE`),
#'   the planning units are every cell of `_1km/idx.tif` with data.
#'
#' @param natdata_dir Character. Path to the national data directory containing
#'   the `_1km` raster template and WTW metadata CSV (`WTW_NAT_PREP_METADATA.csv`).
#'
#' @param project_dir Character. Path to the project directory containing the AOI
#'   planning unit raster (`pu_1km.tif`) and destination folders for output TIFs.
#'
#' @param output_format Character. `"standard"` (the default) or `"sparse"`
#'   (see `setup.toml` `output_format`).
#'
#' @param national Logical. `TRUE` for national sparse inputs, with no AOI
#'   (sparse format only). Default `FALSE`: the planning units are the
#'   project's `aoi/pu_1km.tif` from step 02.
#'
#' @return Side effects: writes national data to the `/tifs` WTW project folder
#'   (standard) or the `/rij` folder (sparse). Invisibly returns the paths of
#'   the TIFs written (standard) or the layer table (sparse).
#'
#' @seealso [constechr::extract_wtw_natdata()],
#'   [constechr::extract_wtw_natdata_sparse()]
#'
#' -----------------------------------------------------------------------------

natdata <- function(natdata_dir, project_dir, output_format = "standard",
                    national = FALSE) {

  if (identical(output_format, "sparse")) {
    # Sparse matrices to rij/<group>.rds, with rij/layers.csv
    aoi_raster <- if (isTRUE(national)) {
      NULL
    } else {
      file.path(project_dir, "aoi", "pu_1km.tif")
    }
    layers <- constechr::extract_wtw_natdata_sparse(
      natdata_dir = natdata_dir,
      project_dir = project_dir,
      aoi_raster = aoi_raster
    )
    return(invisible(layers))
  }

  if (isTRUE(national)) {
    stop("national = TRUE is for the sparse output format only.", call. = FALSE)
  }

  # Extract active national data to tifs/<path>/<prefix><name>.tif
  tifs <- constechr::extract_wtw_natdata(
    natdata_dir = natdata_dir,
    project_dir = project_dir,
    align_file = "aoi/pu_1km_align.tif"
  )

  invisible(tifs)
}
