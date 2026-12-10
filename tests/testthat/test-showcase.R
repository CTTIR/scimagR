showcase_code <- function() {
  path <- system.file("examples", "showcase-figures.R", package = "scimagR")
  local <- test_path("..", "..", "inst", "examples", "showcase-figures.R")
  if (file.exists(local)) path <- local
  env <- new.env(parent = globalenv())
  sys.source(path, envir = env)
  env
}

test_that("static surface projection preserves physical geometry and every triangle", {
  code <- showcase_code()
  # With the camera along R, screen axes are A and S, in unchanged millimetres.
  mesh <- list(vertices = rbind(c(0, 0, 0), c(0, 3, 0), c(0, 0, 4)),
               faces = matrix(1:3, nrow = 1))
  projected <- code$project_surface(mesh, azimuth = 0, elevation = 0)
  expect_equal(projected$x, c(0, 3, 0))
  expect_equal(projected$y, c(0, 0, 4))
  expect_equal(as.numeric(dist(projected[c("x", "y")])), c(3, 4, 5))
  rotated <- code$project_surface(mesh, azimuth = 90, elevation = 0)
  expect_equal(rotated$x, c(0, 0, 0), tolerance = 1e-12)
  expect_equal(rotated$y, projected$y)
  pair <- readRDS(system.file("extdata", "showcase", "spinal-surfaces.rds", package = "scimagR"))
  for (surface in pair[c("cord", "lesion")]) {
    result <- code$project_surface(surface)
    expect_equal(nrow(result), 3L * nrow(surface$faces))
    expect_true(all(is.finite(result$x) & is.finite(result$y)))
  }
})

test_that("offline MRI crops retain dimensions, physical coordinates and provenance", {
  data <- readRDS(system.file("extdata", "showcase", "mri-slices.rds", package = "scimagR"))
  expect_identical(data$units, "mm")
  expect_identical(data$licence, "CC BY 4.0")
  expect_length(data$panels, 6)
  expect_equal(vapply(data$panels, `[[`, character(1), "subject"), rep(c("15", "16", "25"), each = 2))
  for (panel in data$panels) {
    expect_identical(dim(panel$image), dim(panel$cord))
    expect_identical(dim(panel$image), dim(panel$lesion))
    expect_equal(dim(panel$image), c(length(panel$x), length(panel$y)))
    expect_true(all(diff(panel$x) > 0) && all(diff(panel$y) > 0))
    expect_true(is.logical(panel$cord) && is.logical(panel$lesion))
    expect_true(all(nchar(unlist(panel$source_sha256)) == 64L))
  }
})

test_that("both imaging examples render offline as ggplot compositions", {
  skip_if_not_installed("patchwork")
  grDevices::pdf(withr::local_tempfile(fileext = ".pdf"))
  withr::defer(grDevices::dev.off())
  code <- showcase_code()
  data_dir <- system.file("extdata", "showcase", package = "scimagR")
  mri <- code$plot_mri_showcase(readRDS(file.path(data_dir, "mri-slices.rds")))
  surfaces <- code$plot_surface_showcase(readRDS(file.path(data_dir, "spinal-surfaces.rds")))
  expect_s3_class(mri, "patchwork")
  expect_s3_class(surfaces, "patchwork")
  expect_no_warning(patchwork::patchworkGrob(mri))
  expect_no_warning(patchwork::patchworkGrob(surfaces))
})

test_that("interactive surfaces share the static figure palette and physical aspect", {
  skip_if_not_installed("plotly")
  pair <- readRDS(system.file("extdata", "showcase", "spinal-surfaces.rds", package = "scimagR"))
  widget <- plotly::plotly_build(plot_spinal_3d(pair$cord, pair$lesion))$x
  expect_identical(vapply(widget$data, `[[`, character(1), "color"), c("#1565C0", "#D55E00"))
  expect_identical(widget$layout$scene$aspectmode, "data")
  expect_identical(widget$layout$paper_bgcolor, "#FAFAFA")
  expect_true(widget$config$displayModeBar)
  expect_false(widget$config$scrollZoom)
})
