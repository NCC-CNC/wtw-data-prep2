# color_palette() turns a wtw-metadata.csv Color (a ColorBrewer or viridis
# palette name) into the colours of a continuous legend. Step 05 calls it
# with n = NULL; the other arguments are covered here too.

source_pipeline("wtw_fct_color_palette.R")

test_that("a ColorBrewer palette gives all its colours", {
  expect_identical(color_palette("Purples"), RColorBrewer::brewer.pal(9, "Purples"))
  expect_identical(color_palette("Set3"), RColorBrewer::brewer.pal(12, "Set3"))
})

test_that("any other name is a viridis option, with 5 colours", {
  expect_identical(color_palette("viridis"), viridisLite::viridis(5))
  expect_identical(
    color_palette("magma"), viridisLite::viridis(5, option = "magma")
  )
})

test_that("n colours are taken from the start of the palette", {
  expect_identical(color_palette("Blues", 3), RColorBrewer::brewer.pal(3, "Blues"))
  expect_identical(color_palette("viridis", 7), viridisLite::viridis(7))
})

test_that("';' joins palettes, and n spills over into the next one", {
  expect_identical(
    color_palette("Greens;viridis"),
    c(RColorBrewer::brewer.pal(9, "Greens"), viridisLite::viridis(5))
  )
  # Dark2 has 8 colours, so 2 more come from Set1
  expect_identical(
    color_palette("Dark2;Set1", 10),
    c(RColorBrewer::brewer.pal(8, "Dark2"), RColorBrewer::brewer.pal(3, "Set1")[1:2])
  )
})

test_that("\"random\" picks ColorBrewer palettes", {
  set.seed(1)
  x <- color_palette("random")
  expect_true(all(grepl("^#[0-9A-F]{6}$", x)))
  expect_length(color_palette("random", 20), 20)
})

test_that("invalid arguments stop", {
  expect_error(color_palette(c("Blues", "Reds")))
  expect_error(color_palette(NA_character_))
  expect_error(color_palette("Blues", 0))
})
