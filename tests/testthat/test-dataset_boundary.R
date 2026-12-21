# Boundary data units in new_dataset_from_auto() (#26, #29): the boundary
# matrix is always in metres, whatever the planning units' CRS. Projected
# metre grids are covered by the boundary.csv.gz test in test-05_wtw.R.

source_pipeline("wtw_class_Dataset.R")

boundary_matrix <- function(x) {
  unname(as.matrix(new_dataset_from_auto(x)$get_boundary_data()))
}

# WGS 84 ellipsoid
WGS84_A <- 6378137
WGS84_E2 <- 0.00669437999014

# Length (m) of `dlon` degrees along the parallel at `lat` degrees
parallel_arc <- function(lat, dlon) {
  phi <- lat * pi / 180
  n <- WGS84_A / sqrt(1 - WGS84_E2 * sin(phi)^2)
  n * cos(phi) * dlon * pi / 180
}

# Length (m) of the meridian from `lat1` to `lat2` degrees (midpoint rule:
# exact to about 1e-9 for the 0.01 degree cells used here)
meridian_arc <- function(lat1, lat2) {
  phi <- (lat1 + lat2) / 2 * pi / 180
  m <- WGS84_A * (1 - WGS84_E2) / (1 - WGS84_E2 * sin(phi)^2)^1.5
  m * (lat2 - lat1) * pi / 180
}

test_that("lat/long planning units get geodesic boundaries in metres", {
  # 2 rows x 3 cols of 0.01 degree cells; cell 3 (top right) is NA
  #   row 1 (50.01 to 50.02):  1  2  NA
  #   row 2 (50.00 to 50.01):  4  5  6
  x <- terra::rast(
    nrows = 2, ncols = 3, xmin = -100, xmax = -99.97, ymin = 50, ymax = 50.02,
    crs = "EPSG:4326"
  )
  terra::values(x) <- c(1, 2, NA, 4, 5, 6)
  names(x) <- "layer"

  top <- parallel_arc(50.02, 0.01)
  mid <- parallel_arc(50.01, 0.01)
  bottom <- parallel_arc(50.00, 0.01)
  side1 <- meridian_arc(50.01, 50.02)
  side2 <- meridian_arc(50.00, 50.01)

  # rows and columns are the planning units 1 2 4 5 6
  expected <- diag(c(
    rep(top + mid + 2 * side1, 2), rep(mid + bottom + 2 * side2, 3)
  ))
  shared <- list(
    c(1, 2, side1), c(1, 3, mid), c(2, 4, mid), c(3, 4, side2), c(4, 5, side2)
  )
  for (e in shared) expected[e[1], e[2]] <- expected[e[2], e[1]] <- e[3]

  expect_equal(boundary_matrix(x), expected, tolerance = 1e-6)
})

test_that("projected planning units in US survey feet get metres", {
  # 2 x 2 cells of 1000 ft in NAD83 / New York Long Island (ftUS); cell 4 NA
  x <- terra::rast(
    nrows = 2, ncols = 2, xmin = 1e6, xmax = 1002000, ymin = 2e5, ymax = 202000,
    crs = "EPSG:2263"
  )
  terra::values(x) <- c(1, 2, 3, NA)
  names(x) <- "layer"
  ft <- 1200 / 3937 # one US survey foot, in metres

  expected <- diag(4000 * ft, 3)
  expected[1, 2] <- expected[2, 1] <- 1000 * ft
  expected[1, 3] <- expected[3, 1] <- 1000 * ft

  expect_equal(boundary_matrix(x), expected)
})

test_that("projected planning units in metres are left in metres", {
  x <- terra::rast(
    nrows = 2, ncols = 2, xmin = 0, xmax = 2000, ymin = 0, ymax = 2000,
    crs = "EPSG:3978"
  )
  terra::values(x) <- c(1, 2, 3, NA)
  names(x) <- "layer"

  expected <- diag(4000, 3)
  expected[1, 2] <- expected[2, 1] <- 1000
  expected[1, 3] <- expected[3, 1] <- 1000

  expect_equal(boundary_matrix(x), expected)
})
