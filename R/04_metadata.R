#' Create wtw-metadata .csv
#'
#' Reads national WTW species and preparation metadata, combines it with
#' each layer's statistics, and generates a complete WTW metadata CSV for use
#' in the WTW formatting script. The metadata rules (legend, values, colours,
#' labels, names, goals) are [constechr::wtw_layer_metadata()]'s, so both
#' output formats get the same metadata for the same layers.
#'
#' Each layer's statistics are its number of distinct values and its maximum
#' over the planning units, zeros included:
#' - Standard format: read from the TIFs in the project's `tifs` folder.
#' - Sparse format: from `rij/layers.csv`, written by step 03 from the sparse
#'   matrices. Rows are put in the order the standard format lists its TIFs,
#'   so the two formats write the same file.
#'
#' @param project_dir Character. Path to the project directory containing the
#'   `tifs` (standard) or `rij` (sparse) folder and the output `wtw/metadata`
#'   folder.
#'
#' @param natdata_dir Character. Path to the national data directory containing
#'   WTW metadata files:
#'   - `WTW_NAT_SPECIES_METADATA.xlsx`
#'   - `WTW_NAT_PREP_METADATA.csv`
#'
#' @param output_format Character. `"standard"` (the default) or `"sparse"`
#'   (see `setup.toml` `output_format`).
#'
#' @return Side effect: writes wtw-metadata.csv file. Invisibly returns the
#'   metadata as a data frame.
#'
#' -----------------------------------------------------------------------------

create_wtw_metadata <- function(project_dir, natdata_dir,
                                output_format = "standard") {

  # Layer statistics
  layers <- if (identical(output_format, "sparse")) {
    sparse_layer_stats(project_dir)
  } else {
    tif_layer_stats(file.path(project_dir, "tifs"))
  }

  # Metadata rows, from the catalogue (all rows, active and inactive) and the
  # species workbook
  df <- constechr::wtw_layer_metadata(
    layers = layers,
    catalogue = constechr::read_natdata_metadata(
      natdata_dir, active_only = FALSE
    ),
    species = constechr::read_natdata_species_metadata(natdata_dir)
  )

  # Write to csv ----
  write.csv(
    df,
    file.path(project_dir, "wtw/metadata/wtw-metadata.csv"),
    row.names = FALSE
  )
  invisible(df)
}

#' Layer statistics from the standard format's TIFs
#'
#' @param tif_dir Character. The project's `tifs` folder.
#'
#' @return A data frame with one row per TIF, in `list.files()` order: `file`
#'   (the TIF's file name), `subdir` (its folder relative to `tif_dir`, the
#'   catalogue's `path`), `n_values` (distinct values over the planning
#'   units, zeros included) and `max`.
tif_layer_stats <- function(tif_dir) {
  tif_list <- list.files(
    tif_dir, pattern = "\\.tif$", full.names = TRUE, recursive = TRUE
  )
  rel <- list.files(tif_dir, pattern = "\\.tif$", recursive = TRUE)
  stats <- lapply(tif_list, function(path) {
    r <- terra::rast(path)
    # drop categories so stats use the cell values, not the category labels
    if (any(terra::is.factor(r))) levels(r) <- NULL
    r_df <- terra::as.data.frame(r, na.rm = TRUE)
    c(
      n_values = as.numeric(nrow(unique(r_df))),
      max = as.numeric(max(r_df))
    )
  })
  data.frame(
    file = basename(tif_list),
    subdir = ifelse(dirname(rel) == ".", "", dirname(rel)),
    n_values = vapply(stats, `[[`, numeric(1), "n_values"),
    max = vapply(stats, `[[`, numeric(1), "max"),
    stringsAsFactors = FALSE
  )
}

#' Layer statistics from the sparse format's step 03 layer table
#'
#' @param project_dir Character. The project directory, with `rij/layers.csv`.
#'
#' @return A data frame with one row per layer: `file` (the standard format's
#'   TIF file name), `subdir`, `product_id`, `n_values` and `max`, in the
#'   order the standard format lists its TIFs (`tif_layer_stats()`).
sparse_layer_stats <- function(project_dir) {
  path <- file.path(project_dir, "rij", "layers.csv")
  if (!file.exists(path)) {
    stop(
      "No ", path, ": run step 03 with output_format = \"sparse\" first.",
      call. = FALSE
    )
  }
  x <- utils::read.csv(path, stringsAsFactors = FALSE, na.strings = "")
  layers <- data.frame(
    file = x$metadata_file,
    subdir = ifelse(is.na(x$subdir), "", x$subdir),
    product_id = x$product_id,
    n_values = as.numeric(x$n_values),
    max = as.numeric(x$max),
    stringsAsFactors = FALSE
  )
  # list.files() order of tifs/<subdir>/<file>: alphabetical on the full
  # path in the session's collation (not C-locale byte order)
  key <- ifelse(
    nzchar(layers$subdir), file.path(layers$subdir, layers$file), layers$file
  )
  layers <- layers[order(key), , drop = FALSE]
  rownames(layers) <- NULL
  layers
}
