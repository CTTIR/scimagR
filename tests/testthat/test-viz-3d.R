surface_fixture <- function(values, affine = diag(4), units = "mm") {
  path <- tempfile(fileext = ".nii.gz")
  image <- RNifti::asNifti(values)
  attr(affine, "code") <- 2L
  RNifti::sform(image) <- affine
  RNifti::pixunits(image) <- units
  RNifti::writeNifti(image, path)
  path
}

test_that("a boundary voxel has half-voxel extents in rotated physical space", {
  skip_if(!length(find.package("misc3d", quiet = TRUE)), "misc3d is not installed")
  mask <- array(0, c(4, 5, 6))
  mask[1, 3, 5] <- 1
  affine <- rbind(
    c(0, -3, 0, 10), c(2, 0, 0, 20),
    c(0, 0, 4, -10), c(0, 0, 0, 1)
  )
  mesh <- sci_reconstruct_surface(surface_fixture(mask, affine))
  expect_s3_class(mesh, "scimagR_surface")
  expect_equal(
    unname(apply(mesh$vertices, 2, range)),
    cbind(c(2.5, 5.5), c(19, 21), c(4, 8))
  )
  expect_equal(nrow(mesh$vertices), 6L)
  expect_equal(nrow(mesh$faces), 8L)
  expect_true(all(mesh$faces %in% seq_len(6)))
})

test_that("invalid masks and contour levels are rejected", {
  path <- surface_fixture(array(1, c(4, 4, 4)))
  for (level in list(0, 1, NA_real_, Inf, c(.2, .5), "0.5")) {
    expect_error(sci_reconstruct_surface(path, level), "level")
  }
  expect_error(sci_reconstruct_surface(surface_fixture(array(2, c(3, 3, 3)))), "mask")
  expect_error(sci_reconstruct_surface(surface_fixture(array(1, c(3, 3, 3)), units = "m")), "mask")
})

test_that("overlays respect grids, empty lesions and explicit triangle indices", {
  skip_if(!length(find.package("misc3d", quiet = TRUE)), "misc3d is not installed")
  skip_if_not_installed("plotly")
  mask <- array(0, c(8, 8, 8))
  mask[2, 2, 2] <- mask[6, 6, 6] <- 1
  cord <- sci_reconstruct_surface(surface_fixture(mask))
  expect_equal(nrow(cord$faces), 16L)
  lesion <- surface_fixture(mask * 0)
  expect_error(plot_spinal_3d(lesion), "empty")
  widget <- plot_spinal_3d(cord, lesion)
  trace <- plotly::plotly_build(widget)$x$data
  expect_length(trace, 1L)
  expect_equal(as.integer(trace[[1]]$i), cord$faces[, 1] - 1L)
  paired <- plotly::plotly_build(plot_spinal_3d(cord, cord))$x
  expect_length(paired$data, 2L)
  expect_true(paired$layout$showlegend)
  expect_identical(vapply(paired$data, "[[", logical(1), "showscale"), c(FALSE, FALSE))
  expect_identical(vapply(paired$data, "[[", character(1), "color"), c("#159585", "#D85A24"))
  axes <- paired$layout$scene[c("xaxis", "yaxis", "zaxis")]
  expect_equal(unname(vapply(axes, "[[", integer(1), "nticks")), c(3L, 3L, 5L))
  expect_true("resetCameraDefault3d" %in% paired$config$modeBarButtonsToRemove)
  expect_false("resetCameraLastSave3d" %in% paired$config$modeBarButtonsToRemove)
  displaced <- diag(4)
  displaced[2, 4] <- 1
  expect_error(plot_spinal_3d(cord, surface_fixture(mask, displaced)), "grid")
  bad <- cord
  bad$faces[1, 1] <- 0
  expect_error(plot_spinal_3d(bad), "indices")
})

test_that("a coded sheared sform takes priority over a different coded qform", {
  skip_if(!length(find.package("misc3d", quiet = TRUE)), "misc3d is not installed")
  mask <- array(0, c(4, 4, 4))
  mask[2, 2, 2] <- 1
  image <- RNifti::asNifti(mask)
  qform <- diag(4)
  attr(qform, "code") <- 1L
  RNifti::qform(image) <- qform
  sform <- rbind(
    c(-2, 0.75, 0, 3), c(0, 3, 0, -6),
    c(0, 0, 4, 11), c(0, 0, 0, 1)
  )
  attr(sform, "code") <- 2L
  RNifti::sform(image) <- sform
  RNifti::pixunits(image) <- "mm"
  path <- tempfile(fileext = ".nii.gz")
  RNifti::writeNifti(image, path)

  mesh <- sci_reconstruct_surface(path)
  expected <- rbind(
    c(2.75, -3, 15), c(0.75, -3, 15),
    c(1.375, -4.5, 15), c(2.125, -1.5, 15),
    c(1.75, -3, 13), c(1.75, -3, 17)
  )
  sort_rows <- function(x) x[order(x[, 1], x[, 2], x[, 3]), , drop = FALSE]
  expect_equal(sort_rows(mesh$vertices), sort_rows(expected))
  center <- colMeans(expected)
  orientation <- apply(mesh$faces, 1, function(face) {
    v <- mesh$vertices[face, ]
    det(rbind(v[2, ] - v[1, ], v[3, ] - v[1, ], colMeans(v) - center))
  })
  expect_true(all(orientation > 0))
})

test_that("empty masks need no meshing package and unknown spatial frames are rejected", {
  mask <- array(0, c(3, 3, 3))
  mesh <- sci_reconstruct_surface(surface_fixture(mask))
  expect_identical(dim(mesh$faces), c(0L, 3L))
  expect_identical(dim(mesh$vertices), c(0L, 3L))
  path <- tempfile(fileext = ".nii.gz")
  write_sct_nifti(mask, path)
  expect_error(sci_reconstruct_surface(path), "coded")
  withr::local_options(list(scimagR.unknown_spatial_units = "assume_mm"))
  expect_error(sci_reconstruct_surface(surface_fixture(mask, units = "unknown")), "millimetre")
})

test_that("soft-mask contours interpolate using below-threshold neighbours", {
  skip_if(!length(find.package("misc3d", quiet = TRUE)), "misc3d is not installed")
  mask <- array(0, c(5, 5, 5))
  mask[3, 3, 3] <- 1
  mask[4, 3, 3] <- 0.25
  mesh <- sci_reconstruct_surface(surface_fixture(mask))
  expect_equal(range(mesh$vertices[, 1]), c(1.5, 2 + 2 / 3))
})

test_that("optional packages are required only by their respective operations", {
  path <- surface_fixture(array(1, c(3, 3, 3)))
  if (!length(find.package("misc3d", quiet = TRUE))) {
    expect_error(sci_reconstruct_surface(path), "misc3d")
  }
  if (!requireNamespace("plotly", quietly = TRUE)) {
    expect_error(plot_spinal_3d(path), "plotly")
  }
  expect_s3_class(
    sci_reconstruct_surface(surface_fixture(array(0, c(3, 3, 3)))),
    "scimagR_surface"
  )
})

test_that("surface resource checks precede decoding, contouring and rendering", {
  skip_if(!length(find.package("misc3d", quiet = TRUE)), "misc3d is not installed")
  mask <- array(0, c(5, 5, 5))
  mask[3, 3, 3] <- 1
  path <- surface_fixture(mask)
  expect_error(sci_reconstruct_surface(path, max_voxels = 124), "max_voxels")
  expect_error(sci_reconstruct_surface(path, max_triangles = 1), "max_triangles")
  for (limit in list(0, -1, 0.5, NA_real_, Inf)) {
    expect_error(sci_reconstruct_surface(path, max_voxels = limit), "max_voxels")
  }
  full <- surface_fixture(array(1, c(3, 3, 3)))
  expect_error(sci_reconstruct_surface(full, max_voxels = 27), "padded")
  skip_if_not_installed("plotly")
  mesh <- sci_reconstruct_surface(path)
  expect_error(plot_spinal_3d(mesh, max_triangles = 7), "max_triangles")
  expect_error(plot_spinal_3d(mesh, mesh, max_triangles = 15), "max_triangles")
})

test_that("surface input cannot contain impossible or degenerate geometry", {
  skip_if_not_installed("plotly")
  mesh <- structure(list(
    vertices = rbind(c(0, 0, 0), c(1, 0, 0), c(0, 1, 0)),
    faces = matrix(1:3, ncol = 3), affine = diag(4),
    dimensions = rep(3L, 3), level = 0.5
  ), class = "scimagR_surface")
  expect_s3_class(plot_spinal_3d(mesh), "plotly")
  bad <- mesh
  bad$vertices[1, 1] <- 1e12
  expect_error(plot_spinal_3d(bad), "outside")
  bad <- mesh
  bad$vertices[3, ] <- c(2, 0, 0)
  expect_error(plot_spinal_3d(bad), "zero-area")
  bad <- mesh
  diag(bad$affine)[1:3] <- 1e200
  expect_error(plot_spinal_3d(bad), "grid")
})

test_that("oversized header is rejected before the full payload validator", {
  path <- surface_fixture(array(0, c(4, 4, 4)))
  local_mocked_bindings(
    sct_validate_image = function(...) stop("Full payload validator ran prematurely")
  )
  expect_error(sci_reconstruct_surface(path, max_voxels = 63), "input mask exceeds max_voxels")
})

test_that("initial camera distance adapts to the full extent of both displayed layers", {
  skip_if_not_installed("plotly")
  compact <- structure(list(
    vertices = rbind(c(0, 0, 0), c(1, 0, 0), c(0, 1, 1)),
    faces = matrix(1:3, ncol = 3), affine = diag(4),
    dimensions = c(3L, 3L, 120L), level = 0.5
  ), class = "scimagR_surface")
  distant <- compact
  distant$vertices[, 3] <- distant$vertices[, 3] + 100
  scene <- function(...) plotly::plotly_build(plot_spinal_3d(...))$x$layout$scene
  close <- scene(compact)
  wide <- scene(compact, distant)
  expect_length(close$camera$eye, 3L)
  expect_equal(close$aspectmode, "data")
  expect_equal(wide$aspectmode, "data")
  expect_gt(wide$camera$eye$x, close$camera$eye$x)
  flat <- compact
  flat$vertices[, 3] <- 0
  expect_true(all(is.finite(unlist(scene(flat)$camera$eye))))
})

test_that("a fresh headless R process reconstructs without a Tk display warning", {
  skip_if(!length(find.package("misc3d", quiet = TRUE)), "misc3d is not installed")
  mask <- array(0, c(3, 3, 3))
  mask[2, 2, 2] <- 1
  path <- surface_fixture(mask)
  project <- normalizePath(test_path("..", ".."))
  args_file <- tempfile(fileext = ".rds")
  saveRDS(list(libs = .libPaths(), project = project, mask = path), args_file)
  script <- tempfile(fileext = ".R")
  writeLines(c(
    "args <- readRDS(commandArgs(TRUE)[1L])",
    ".libPaths(args$libs)",
    'Sys.unsetenv("DISPLAY")',
    'if (file.exists(file.path(args$project, "R", "viz-3d.R"))) {',
    "  pkgload::load_all(args$project, quiet = TRUE)",
    "} else { library(scimagR) }",
    "options(warn = 2)",
    'stopifnot(!isNamespaceLoaded("misc3d"))',
    "mesh <- sci_reconstruct_surface(args$mask)",
    "stopifnot(nrow(mesh$vertices) == 6L, nrow(mesh$faces) == 8L)"
  ), script)
  log <- tempfile()
  status <- system2(file.path(R.home("bin"), "Rscript"),
    c("--vanilla", shQuote(script), shQuote(args_file)),
    stdout = log, stderr = log
  )
  expect_equal(status, 0L, info = paste(readLines(log), collapse = "\n"))
})
