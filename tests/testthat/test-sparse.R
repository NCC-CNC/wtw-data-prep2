# Sparse output format (setup.toml output_format = "sparse"): steps 01 to 05
# on the fixture, for the fixture AOI and nationally. The sparse inputs must
# hold the same layers, names, values, goals and metadata as the standard
# project built from the same NAT_DATA and AOI (see test-05_wtw.R for the
# standard project's attribute.csv.gz values).

source_pipeline(c(
  "01_init_project_folder.R", "02_aoi_to_1km_grid.R", "03_natdata.R",
  "04_metadata.R", "05_wtw.R"
))

skip_if_not(
  all(vapply(
    c(
      "extract_wtw_natdata_sparse", "write_wtw_sparse_project",
      "wtw_layer_metadata", "read_natdata_species_metadata"
    ),
    exists, logical(1),
    envir = asNamespace("constechr"), inherits = FALSE
  )),
  "constechr has no sparse format functions (needs 0.5.0)"
)

NATDATA_SP <- make_natdata()

# Runs the sparse pipeline (01 to 05) on a new project; national without AOI
make_sparse_project <- function(national = FALSE) {
  project_dir <- new_temp_dir("sparse")
  suppressMessages(suppressWarnings({
    init_project_folder(project_dir, output_format = "sparse")
    if (!national) {
      write_fixture_aoi(file.path(project_dir, "aoi"))
      aoi_to_grid(NATDATA_SP, project_dir, aoi_shp = "fixture_aoi.shp")
    }
    natdata(
      NATDATA_SP, project_dir, output_format = "sparse", national = national
    )
    create_wtw_metadata(project_dir, NATDATA_SP, output_format = "sparse")
    build_wtw_sparse(project_dir, "wtw/metadata/wtw-metadata.csv")
  }))
  project_dir
}

# Reads the final sparse matrices of a project, bound into one matrix
# (layers x planning units), rows named after the layers
read_sparse_layers <- function(project_dir) {
  wtw_dir <- file.path(project_dir, "wtw")
  layers <- utils::read.csv(file.path(wtw_dir, "layers.csv"))
  do.call(rbind, lapply(file.path(wtw_dir, unique(layers$file)), readRDS))
}

# The standard project's attribute.csv.gz values (test-05_wtw.R) for the 5
# planning units (cells 22 23 32 33 34), as layers x planning units
STANDARD_ATTRIBUTES <- rbind(
  T_NAT_HABITAT_Forest_fixture_ha = c(0.5, 10.25, 0, 100, 42.75),
  T_NAT_ECCC_CH_SPA = c(5, 12, 0, 7, 3),
  T_NAT_ECCC_CH_SPB = c(4, 0, 0, 0, 0),
  T_NAT_ECCC_CH_SPC = c(2, 2, 2, 2, 2),
  W_NAT_Carbon_fixture_t = c(0, 2, 4.5, 8, 16),
  I_NAT_Protected_fixture = c(1, 0, 0, 1, 0),
  E_NAT_Urban_fixture = c(0, 0, 0, 0, 1)
)

PROJECT_SP <- make_sparse_project()

# --- step 01 -----------------------------------------------------------------

test_that("init_project_folder() makes only the sparse format's folders", {
  project_dir <- file.path(new_temp_dir("init"), "project")
  init_project_folder(project_dir, output_format = "sparse")
  expect_setequal(
    list.dirs(project_dir, full.names = FALSE, recursive = TRUE)[-1],
    c("aoi", "dataprep", "rij", "wtw", "wtw/metadata")
  )
  expect_true(file.exists(file.path(project_dir, "dataprep", "dataprep.csv")))
})

# --- step 04: same metadata as the standard format ---------------------------

test_that("wtw-metadata.csv is the standard format's, byte for byte", {
  skip_if_not_installed("openxlsx")
  standard <- make_project(NATDATA_SP)
  create_wtw_metadata(standard, NATDATA_SP)
  meta <- file.path("wtw", "metadata", "wtw-metadata.csv")
  expect_identical(
    readLines(file.path(PROJECT_SP, meta)),
    readLines(file.path(standard, meta))
  )
  expect_identical(
    read_csv_chr(file.path(PROJECT_SP, meta)), expected_wtw_metadata()
  )
})

# --- step 05: same layers, names, values and goals ---------------------------

test_that("the sparse layers equal the standard attribute.csv.gz", {
  skip_if_not_installed("openxlsx")
  x <- read_sparse_layers(PROJECT_SP)
  expect_s4_class(x, "dgCMatrix")
  expect_setequal(rownames(x), rownames(STANDARD_ATTRIBUTES))
  expect_identical(
    unname(as.matrix(x[rownames(STANDARD_ATTRIBUTES), ])),
    unname(STANDARD_ATTRIBUTES)
  )
  # no stored zeros
  expect_false(any(x@x == 0))
})

test_that("layers.csv carries the metadata and goals by layer name", {
  skip_if_not_installed("openxlsx")
  layers <- utils::read.csv(
    file.path(PROJECT_SP, "wtw", "layers.csv"), stringsAsFactors = FALSE
  )
  meta <- expected_wtw_metadata()
  k <- match(layers$metadata_file, meta$File)
  expect_false(anyNA(k))
  expect_identical(layers$type, meta$Type[k])
  is_theme <- layers$type == "theme"
  expect_identical(layers$theme[is_theme], meta$Theme[k][is_theme])
  goals <- suppressWarnings(as.numeric(meta$Goal[k]))
  expect_identical(layers$goal, goals)
  expect_identical(
    layers$name[layers$metadata_file == "T_NAT_ECCC_CH_SPA.tif"],
    "T_NAT_ECCC_CH_SPA"
  )
})

test_that("the planning units and boundary match the standard project", {
  skip_if_not_installed("openxlsx")
  wtw_dir <- file.path(PROJECT_SP, "wtw")
  expect_identical(
    readRDS(file.path(wtw_dir, "pu_cells.rds")), c(22L, 23L, 32L, 33L, 34L)
  )
  pu <- terra::rast(file.path(wtw_dir, "planning_units.tif"))
  expect_true(terra::compareGeom(
    pu, terra::rast(file.path(PROJECT_SP, "aoi", "pu_1km.tif")),
    stopOnError = FALSE
  ))
  expect_identical(file_values(file.path(wtw_dir, "planning_units.tif")),
                   c(1, 2, NA, 3, 4, 5))

  # as boundary.csv.gz in test-05_wtw.R: perimeters 4000 m, shared 1000 m
  # edges 22-23, 22-32, 23-33, 32-33, 33-34
  bm <- as.matrix(readRDS(file.path(wtw_dir, "boundary.rds")))
  expected <- diag(4000, 5)
  for (e in list(c(1, 2), c(1, 3), c(2, 4), c(3, 4), c(4, 5))) {
    expected[e[1], e[2]] <- expected[e[2], e[1]] <- 1000
  }
  expect_equal(unname(bm), expected)
})

test_that("the feature with no values in the AOI is listed as dropped", {
  skip_if_not_installed("openxlsx")
  dropped <- utils::read.csv(
    file.path(PROJECT_SP, "wtw", "dropped_layers.csv"),
    stringsAsFactors = FALSE
  )
  expect_true("T_NAT_ECCC_CH_SPD" %in% dropped$name)
})

test_that("check 4: a manual legend that doesn't match the values stops", {
  skip_if_not_installed("openxlsx")
  project_dir <- copy_dir(PROJECT_SP, "sparse")
  path <- file.path(project_dir, "wtw", "metadata", "wtw-metadata.csv")
  meta <- read_csv_chr(path)
  meta$Values[meta$File == "T_NAT_ECCC_CH_SPB.tif"] <- "0, 5"
  utils::write.csv(meta, path, row.names = FALSE)
  expect_error(
    build_wtw_sparse(project_dir, "wtw/metadata/wtw-metadata.csv"),
    "T_NAT_ECCC_CH_SPB.tif"
  )
})

# --- national: no AOI --------------------------------------------------------

test_that("national sparse inputs cover every template cell with data", {
  skip_if_not_installed("openxlsx")
  project_dir <- make_sparse_project(national = TRUE)
  wtw_dir <- file.path(project_dir, "wtw")
  data_cells <- setdiff(1:100, fixture_na_cells())

  expect_false(file.exists(file.path(project_dir, "aoi", "pu_1km.tif")))
  expect_identical(readRDS(file.path(wtw_dir, "pu_cells.rds")), data_cells)
  x <- read_sparse_layers(project_dir)
  expect_identical(ncol(x), length(data_cells))

  # the AOI's planning units hold the same values as the AOI run
  j <- match(c(22, 23, 32, 33, 34), data_cells)
  expect_identical(
    unname(as.matrix(x[rownames(STANDARD_ATTRIBUTES), j])),
    unname(STANDARD_ATTRIBUTES)
  )
  # SPD has values outside the AOI, so it is kept nationally
  expect_true("T_NAT_ECCC_CH_SPD" %in% rownames(x))
})

test_that("natdata() refuses national = TRUE for the standard format", {
  expect_error(
    natdata(NATDATA_SP, new_temp_dir("p"), national = TRUE),
    "sparse output format only"
  )
})
