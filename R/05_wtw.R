#' Build a WTW Project
#'
#' Constructs a complete WTW (Where to Work) project from project directory inputs,
#' metadata, and raster datasets. This function validates raster alignment with
#' planning units, organizes theme, weight, include, and exclude layers, and
#' writes a fully configured WTW project.
#'
#' @param project_dir Character. Path to the project directory containing:
#' - `aoi/`: Directory with the planning unit raster.
#' - `tifs/`: Directory with format-ready input raster files.
#' - `wtw/metadata/`: Directory with the WTW metadata CSV file.
#' Configured via `project_dir` under the `[local]` table in `setup.toml`.
#'
#' @param punits Character. Relative path (from `project_dir`) to the planning
#' unit raster file (e.g., `"aoi/pu_1km.tif"`). Configured via `punits` under
#' the `[local]` table in `setup.toml`.
#'
#' @param wtw_metadata Character. Relative path (from `project_dir`) to the
#' WTW metadata CSV file describing raster layers
#' (e.g., `"wtw/metadata/wtw-metadata.csv"`). Configured via `wtw_metadata`
#' under the `[local]` table in `setup.toml`.
#'
#' @param author Character. Name of the project author. Configured via `author`
#' under the `[wtw]` table in `setup.toml`.
#'
#' @param email Character. Email address of the project author. Configured via
#' `email` under the `[wtw]` table in `setup.toml`.
#'
#' @param groups Character. User groups that will have access to the project.
#' Options include "public" or "private". If set to "public", the WTW project
#' copied to the server will be made available for public access. Configured via
#' `groups` under the `[wtw]` table in `setup.toml`.
#'
#' @param project_name Character. Display name of the WTW project. Configured
#' via `project_name` under the `[wtw]` table in `setup.toml`.
#'
#' @param file_name Character. Base name for output project files. Configured
#' via `file_name` under the `[wtw]` table in `setup.toml`.
#'
#'  @return Side effects: writes 4 WTW project files to `<project_dir>/wtw`:
#'  - `<file_name>-configs.yaml`
#'  - `<file_name>-spatial.tif`
#'  - `<file_name>-attribute.csv.gz`
#'  - `<file_name>-boundary.csv.gz`
#'
#'------------------------------------------------------------------------------

# Source functions
source("R/wtw_class_Dataset.R")
source("R/wtw_fct_enc2ascii.R")
source("R/wtw_fct_color_palette.R")
source("R/wtw_fct_write_project.R")
source("R/fct_validate_manual_legend.R")
build_wtw_project <- function(
  project_dir,
  punits,
  wtw_metadata,
  author,
  email,
  groups,
  project_name,
  file_name
) {
  # Build file paths
  meta_path <- file.path(project_dir, wtw_metadata)
  pu_path <- file.path(project_dir, punits)

  # Recursively get all TIFs in the project /tif directory
  tif_files_full_path <- list.files(
    file.path(project_dir, "tifs"),
    pattern = "\\.tif$",
    recursive = TRUE,
    full.names = TRUE
  )

  # Create TIF tibble
  tif_tbl <- tibble::tibble(
    full_path = tif_files_full_path,
    folder = dirname(tif_files_full_path),
    name = basename(tif_files_full_path)
  )

  # Import formatted wtw-metadata.csv as tibble and join tif_tbl
  meta_encoding <- readr::guess_encoding(meta_path)$encoding[1]
  metadata <- readr::read_csv(
    meta_path,
    locale = readr::locale(encoding = meta_encoding),
    show_col_types = FALSE,
    comment = ""
  ) |>
    dplyr::left_join(tif_tbl, by = c("File" = "name"))

  # Validate metadata
  valid_types <- c("theme", "include", "weight", "exclude")

  ## Check 1: metadata files not found in tifs/
  missing_idx <- which(is.na(metadata$full_path))
  if (length(missing_idx) > 0) {
    stop(
      "The following files are listed in metadata but not found in tifs/:\n",
      paste0(
        "  - Row ",
        missing_idx + 1,
        ": ",
        metadata$File[missing_idx],
        " (Name: '",
        metadata$Name[missing_idx],
        "'",
        ", Type: '",
        metadata$Type[missing_idx],
        "')",
        collapse = "\n"
      )
    )
  }

  ## Check 2: tif files not referenced in metadata
  missing_from_meta <- tif_tbl$name[!tif_tbl$name %in% metadata$File]
  if (length(missing_from_meta) > 0) {
    stop(
      "The following tif files have no entry in the metadata:\n",
      paste0("  - ", missing_from_meta, collapse = "\n")
    )
  }

  ## Check 3: invalid Type values
  invalid_types <- metadata[!metadata$Type %in% valid_types, c("File", "Type")]
  if (nrow(invalid_types) > 0) {
    stop(
      "The following metadata rows have invalid Type values (must be one of: ",
      paste(valid_types, collapse = ", "),
      "):\n",
      paste0(
        "  - ",
        invalid_types$File,
        " (Type = '",
        invalid_types$Type,
        "')",
        collapse = "\n"
      )
    )
  }

  ## Import planning unit raster
  pu <- terra::rast(pu_path)

  # Import rasters -------------------------------------------------------------

  ## Import theme, weight, include and exclude rasters as a list of SpatRaster
  ## objects. If raster variable does not compare to planning unit, re-project raster
  ## variable so it aligns to the study area.
  ## Also validates manual legend rows: raster unique values vs Values/Color/Labels.
  manual_legend_msgs <- character(0)
  raster_data <- lapply(seq_len(nrow(metadata)), function(i) {
    raster_x <- terra::rast(metadata$full_path[i])
    names(raster_x) <- tools::file_path_sans_ext(basename(metadata$full_path[
      i
    ]))

    # Check 4: validate manual legend lengths against raster unique values
    if (metadata$Legend[i] == "manual") {
      legend_errors <- validate_manual_legend(
        raster_x,
        metadata$Values[i],
        metadata$Color[i],
        metadata$Labels[i]
      )
      if (length(legend_errors) > 0) {
        msg <- sprintf(
          "  - Row %d: %s (Name: '%s')\n    %s",
          i + 1,
          metadata$File[i],
          metadata$Name[i],
          paste(legend_errors, collapse = "; ")
        )
        manual_legend_msgs <<- c(manual_legend_msgs, msg)
      }
    }

    # Align to planning unit if needed
    if (terra::compareGeom(pu, raster_x, stopOnError = FALSE)) {
      raster_x
    } else {
      print(paste0(names(raster_x), ": can not stack"))
      print(paste0("... aligning to ", names(pu)))
      terra::project(raster_x, y = pu, method = "near")
    }
  })

  ## Check 4: stop if any manual legend mismatches were found
  if (length(manual_legend_msgs) > 0) {
    stop(
      "Mismatch between raster values and metadata for manual legends:\n",
      paste(manual_legend_msgs, collapse = "\n")
    )
  }

  ## Convert list to a combined SpatRaster
  raster_data <- do.call(c, raster_data)

  ## Drop layers that have only zero or NA values, and their matching metadata rows
  layer_sums <- terra::global(raster_data, "sum", na.rm = TRUE)$sum
  nonzero_idx <- which(!is.na(layer_sums) & layer_sums != 0)
  dropped <- metadata$File[setdiff(seq_len(nrow(metadata)), nonzero_idx)]

  ## Stop if nothing, or no theme, is left: a WTW project needs a theme
  if (length(nonzero_idx) == 0) {
    stop(
      "All ", nrow(metadata), " layer(s) have only zero/NA values in the ",
      "AOI, so there is no WTW project to build.",
      call. = FALSE
    )
  }
  if (!any(metadata$Type[nonzero_idx] == "theme")) {
    stop(
      "No theme layer has values in the AOI, and a WTW project needs at ",
      "least one. Theme layers with all zero/NA values:\n",
      paste0("  - ", metadata$File[metadata$Type == "theme"], collapse = "\n"),
      call. = FALSE
    )
  }
  if (length(dropped) > 0) {
    warning(
      "Dropping ", length(dropped), " layer(s) with all zero/NA values in the AOI:\n",
      paste0("  - ", dropped, collapse = "\n"),
      call. = FALSE
    )
  }
  raster_data <- raster_data[[nonzero_idx]]
  metadata <- metadata[nonzero_idx, ]

  # Pre-processing -------------------------------------------------------------

  ## Prepare theme inputs ----
  theme_data <- raster_data[[which(metadata$Type == "theme")]]
  names(theme_data) <- gsub(".", "_", names(theme_data), fixed = TRUE)
  theme_names <- metadata$Name[metadata$Type == "theme"]
  theme_groups <- metadata$Theme[metadata$Type == "theme"]
  theme_colors <- metadata$Color[metadata$Type == "theme"]
  theme_units <- metadata$Unit[metadata$Type == "theme"]
  theme_visible <- metadata$Visible[metadata$Type == "theme"]
  theme_provenance <- metadata$Provenance[metadata$Type == "theme"]
  theme_hidden <- metadata$Hidden[metadata$Type == "theme"]
  theme_legend <- metadata$Legend[metadata$Type == "theme"]
  theme_labels <- metadata$Labels[metadata$Type == "theme"]
  theme_values <- metadata$Values[metadata$Type == "theme"]
  theme_goals <- metadata$Goal[metadata$Type == "theme"]
  theme_downloadble <- metadata$Downloadable[metadata$Type == "theme"]

  ## Prepare weight inputs (if there are any) ----
  if ("weight" %in% unique(metadata$Type)) {
    weight_data <- raster_data[[which(metadata$Type == "weight")]]
    weight_data <- terra::clamp(weight_data, lower = 0)
    weight_names <- metadata$Name[metadata$Type == "weight"]
    weight_colors <- metadata$Color[metadata$Type == "weight"]
    weight_units <- metadata$Unit[metadata$Type == "weight"]
    weight_visible <- metadata$Visible[metadata$Type == "weight"]
    weight_hidden <- metadata$Hidden[metadata$Type == "weight"]
    weight_provenance <- metadata$Provenance[metadata$Type == "weight"]
    weight_legend <- metadata$Legend[metadata$Type == "weight"]
    weight_labels <- metadata$Labels[metadata$Type == "weight"]
    weight_values <- metadata$Values[metadata$Type == "weight"]
    weight_downloadble <- metadata$Downloadable[metadata$Type == "weight"]
  } else {
    weight_data <- NULL
    weights_params <- NULL # no weights in project
  }

  ## Prepare include inputs (if there are any) ----
  if ("include" %in% unique(metadata$Type)) {
    include_data <- raster_data[[which(metadata$Type == "include")]]
    include_data <- terra::classify(
      include_data,
      matrix(c(-Inf, 0.5, 0, 0.5, Inf, 1), ncol = 3, byrow = TRUE)
    )
    include_names <- metadata$Name[metadata$Type == "include"]
    include_colors <- metadata$Color[metadata$Type == "include"]
    include_units <- metadata$Unit[metadata$Type == "include"]
    include_visible <- metadata$Visible[metadata$Type == "include"]
    include_provenance <- metadata$Provenance[metadata$Type == "include"]
    include_legend <- metadata$Legend[metadata$Type == "include"]
    include_labels <- metadata$Labels[metadata$Type == "include"]
    include_hidden <- metadata$Hidden[metadata$Type == "include"]
    include_downloadble <- metadata$Downloadable[metadata$Type == "include"]
  } else {
    include_data <- NULL
    includes_params <- NULL # no includes in project
  }

  ## Prepare exclude inputs (if there are any) ----
  if ("exclude" %in% unique(metadata$Type)) {
    exclude_data <- raster_data[[which(metadata$Type == "exclude")]]
    exclude_data <- terra::classify(
      exclude_data,
      matrix(c(-Inf, 0.5, 0, 0.5, Inf, 1), ncol = 3, byrow = TRUE)
    )
    exclude_names <- metadata$Name[metadata$Type == "exclude"]
    exclude_colors <- metadata$Color[metadata$Type == "exclude"]
    exclude_units <- metadata$Unit[metadata$Type == "exclude"]
    exclude_visible <- metadata$Visible[metadata$Type == "exclude"]
    exclude_provenance <- metadata$Provenance[metadata$Type == "exclude"]
    exclude_legend <- metadata$Legend[metadata$Type == "exclude"]
    exclude_labels <- metadata$Labels[metadata$Type == "exclude"]
    exclude_hidden <- metadata$Hidden[metadata$Type == "exclude"]
    exclude_downloadable <- metadata$Downloadable[metadata$Type == "exclude"]
  } else {
    exclude_data <- NULL
    excludes_params <- NULL # no excludes in project
  }

  # Build WTW dataset -----------------------------------------------------------
  dataset <- new_dataset_from_auto(
    c(theme_data, weight_data, include_data, exclude_data)
  )

  # Build the themes_params list -----------------------------------------------
  themes_params <- lapply(unique(theme_groups), function(x) {
    # Get indices for features in this group
    idx <- which(theme_groups == x)
    # Build feature list
    features <- lapply(idx, function(i) {
      if (theme_legend[i] == "manual") {
        legend <- list(
          type = "manual",
          # values = c(as.numeric(trimws(unlist(strsplit(theme_values[i], ","))))),
          colors = c(trimws(unlist(strsplit(theme_colors[i], ",")))),
          labels = c(trimws(unlist(strsplit(theme_labels[i], ","))))
        )
      } else {
        legend <- list(
          type = "continuous",
          colors = color_palette(theme_colors[i])
        )
      }
      list(
        name = theme_names[i],
        variable = list(
          index = names(theme_data)[i],
          units = theme_units[i],
          legend = legend,
          provenance = theme_provenance[i]
        ),
        status = TRUE,
        visible = theme_visible[i],
        hidden = theme_hidden[i],
        downloadable = theme_downloadble[i],
        goal = theme_goals[i],
        limit_goal = 0
      )
    })
    list(
      name = x,
      feature = features
    )
  })

  #  Build the weight_params list ------------------------------------------------
  if (!is.null(weight_data)) {
    weights_params <- lapply(seq_len(terra::nlyr(weight_data)), function(i) {
      # Legend setup
      if (weight_legend[i] == "manual") {
        legend <- list(
          type = "manual",
          colors = trimws(unlist(strsplit(weight_colors[i], ","))),
          labels = trimws(unlist(strsplit(weight_labels[i], ",")))
        )
      } else {
        legend <- list(
          type = "continuous",
          colors = color_palette(weight_colors[i])
        )
      }
      list(
        name = weight_names[i],
        variable = list(
          index = names(weight_data)[i],
          units = weight_units[i],
          legend = legend,
          provenance = weight_provenance[i]
        ),
        status = TRUE,
        visible = weight_visible[i],
        hidden = weight_hidden[i],
        downloadable = weight_downloadble[i],
        factor = 0
      )
    })
  }

  #  Build the include_params list ---------------------------------------------
  if (!is.null(include_data)) {
    includes_params <- lapply(seq_len(terra::nlyr(include_data)), function(i) {
      legend <- list(
        type = "manual",
        colors = trimws(unlist(strsplit(include_colors[i], ","))),
        labels = trimws(unlist(strsplit(include_labels[i], ",")))
      )
      list(
        name = include_names[i],
        variable = list(
          index = names(include_data)[i],
          units = include_units[i],
          legend = legend,
          provenance = include_provenance[i]
        ),
        mandatory = FALSE,
        status = TRUE,
        visible = include_visible[i],
        hidden = include_hidden[i],
        downloadable = include_downloadble[i],
        overlap = NA_character_
      )
    })
  }

  #  Build the exclude_params list ---------------------------------------------
  if (!is.null(exclude_data)) {
    excludes_params <- lapply(seq_len(terra::nlyr(exclude_data)), function(i) {
      legend <- list(
        type = "manual",
        colors = trimws(unlist(strsplit(exclude_colors[i], ","))),
        labels = trimws(unlist(strsplit(exclude_labels[i], ",")))
      )
      list(
        name = exclude_names[i],
        variable = list(
          index = names(exclude_data)[i],
          units = exclude_units[i],
          legend = legend,
          provenance = exclude_provenance[i]
        ),
        mandatory = FALSE,
        status = TRUE,
        visible = exclude_visible[i],
        hidden = exclude_hidden[i],
        downloadable = exclude_downloadable[i],
        overlap = NA_character_
      )
    })
  }

  # Write WTW project ----------------------------------------------------------
  ## to the project's wtw folder, which step 01 creates (lower case: the
  ## same folder as WTW only on a case-insensitive file system)
  wtw_dir <- file.path(project_dir, "wtw")
  write_project(
    themes_params = themes_params,
    weights_params = weights_params,
    includes_params = includes_params,
    excludes_params = excludes_params,
    dataset = dataset,
    name = project_name,
    path = file.path(wtw_dir, paste0(file_name, "-configs.yaml")),
    spatial_path = file.path(wtw_dir, paste0(file_name, "-spatial.tif")),
    attribute_path = file.path(wtw_dir, paste0(file_name, "-attribute.csv.gz")),
    boundary_path = file.path(wtw_dir, paste0(file_name, "-boundary.csv.gz")),
    mode = "advanced",
    user_groups = groups,
    author_name = author,
    author_email = email
  )

  # Clear environment ----------------------------------------------------------
  ## Comment these lines below to keep all the objects in the R session
  rm(list = ls())
  gc()
}

#' Build sparse WTW inputs
#'
#' The sparse output format's step 05 (`setup.toml` `output_format =
#' "sparse"`): applies step 05's rules to step 03's sparse matrices (in
#' `rij/`) using the project's WTW metadata, and writes the sparse inputs for
#' scripted WTW workflows to the project's `wtw` folder, using
#' [constechr::write_wtw_sparse_project()]. The same rules as
#' `build_wtw_project()`: layers whose values sum to 0 are dropped with a
#' warning, theme names have `.` replaced by `_`, weights are clamped at 0,
#' and includes and excludes become 0/1 at 0.5. Goals, names and the other
#' metadata come from `wtw-metadata.csv`, so edits to it carry through.
#'
#' Before writing, manual legends are checked against each layer's distinct
#' values (check 4 of `build_wtw_project()`), from `rij/layers.csv`. Checks 1
#' to 3 are made by [constechr::write_wtw_sparse_project()].
#'
#' @param project_dir Character. Path to the project directory containing
#' `rij/` (step 03) and the WTW metadata CSV.
#'
#' @param wtw_metadata Character. Relative path (from `project_dir`) to the
#' WTW metadata CSV file (e.g., `"wtw/metadata/wtw-metadata.csv"`).
#'
#' @return Side effects: writes the sparse inputs to `<project_dir>/wtw`:
#' one sparse matrix per layer group (`species/<group>.rds`,
#' `<type>_<folder>.rds`), `layers.csv` (whose `file` column lists the
#' matrices), `dropped_layers.csv`, `boundary.rds`, `planning_units.tif` and
#' `pu_cells.rds`. Invisibly returns the final layer table.
#'
#'------------------------------------------------------------------------------
build_wtw_sparse <- function(project_dir, wtw_metadata) {
  meta_path <- file.path(project_dir, wtw_metadata)
  layers_path <- file.path(project_dir, "rij", "layers.csv")
  if (!file.exists(layers_path)) {
    stop(
      "No ", layers_path, ": run step 03 with output_format = \"sparse\" ",
      "first.",
      call. = FALSE
    )
  }

  # Check 4: manual legends against each layer's distinct values
  meta_encoding <- readr::guess_encoding(meta_path)$encoding[1]
  metadata <- readr::read_csv(
    meta_path,
    locale = readr::locale(encoding = meta_encoding),
    show_col_types = FALSE,
    comment = ""
  )
  layers <- utils::read.csv(
    layers_path, stringsAsFactors = FALSE, na.strings = "",
    colClasses = c(values = "character")
  )
  manual_legend_msgs <- character(0)
  for (i in which(metadata$Legend == "manual")) {
    k <- match(metadata$File[i], layers$metadata_file)
    if (is.na(k)) next # a missing layer is check 1's error
    layer_values <- if (layers$n_values[k] > 5) {
      # more distinct values than step 03 records: only the count is used
      seq_len(layers$n_values[k])
    } else {
      as.numeric(strsplit(layers$values[k], ",", fixed = TRUE)[[1]])
    }
    legend_errors <- validate_manual_legend(
      layer_values, metadata$Values[i], metadata$Color[i], metadata$Labels[i]
    )
    if (length(legend_errors) > 0) {
      manual_legend_msgs <- c(
        manual_legend_msgs,
        sprintf(
          "  - Row %d: %s (Name: '%s')\n    %s",
          i + 1, metadata$File[i], metadata$Name[i],
          paste(legend_errors, collapse = "; ")
        )
      )
    }
  }
  if (length(manual_legend_msgs) > 0) {
    stop(
      "Mismatch between layer values and metadata for manual legends:\n",
      paste(manual_legend_msgs, collapse = "\n")
    )
  }

  out <- constechr::write_wtw_sparse_project(
    project_dir = project_dir,
    metadata = meta_path,
    rij_dir = "rij",
    output_dir = "wtw"
  )
  invisible(out)
}
