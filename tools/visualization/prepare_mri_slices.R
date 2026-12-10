# Export only the six displayed crops from the fixed, attributed public example.
# Usage: Rscript tools/visualization/prepare_mri_slices.R manifest.csv [output.rds]
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) %in% 1:2)
manifest <- read.csv(args[[1]], colClasses = "character")
sources <- read.csv("inst/extdata/showcase/mri-sources.csv", colClasses = "character")
stopifnot(!anyDuplicated(manifest$subject), setequal(manifest$subject, sources$subject))
roles <- c("input", "cord", "lesion")
panels <- list()
for (subject in sources$subject) {
  row <- manifest[manifest$subject == subject, ]
  reference <- sources[sources$subject == subject, ]
  images <- lapply(roles, function(role) {
    path <- row[[role]]
    if (!grepl("^(/|[A-Za-z]:)", path)) path <- file.path(dirname(args[[1]]), path)
    stopifnot(digest::digest(path, algo = "sha256", file = TRUE) == reference[[paste0(role, "_sha256")]])
    image <- RNifti::readNifti(path)
    stopifnot(bitwAnd(as.integer(RNifti::niftiHeader(image)$xyzt_units), 7L) == 2L)
    RNifti::orientation(image) <- "RAS"
    image
  })
  affine <- RNifti::xform(images[[1]], useQuaternionFirst = FALSE)
  stopifnot(all(vapply(images, function(x) {
    identical(dim(x), dim(images[[1]])) &&
      max(abs(RNifti::xform(x, useQuaternionFirst = FALSE) - affine)) < 1e-4
  }, logical(1))))
  # This example has axis-aligned RAS grids. Do not silently flatten oblique data.
  stopifnot(max(abs(affine[1:3, 1:3] - diag(diag(affine)[1:3]))) < 1e-4)
  spacing <- diag(affine)[1:3]
  stopifnot(all(spacing > 0))
  arrays <- lapply(images, as.array)
  arrays[[2]] <- arrays[[2]] > 0.5
  arrays[[3]] <- arrays[[3]] > 0.5
  z <- which.max(apply(arrays[[3]], 3, sum))
  xy <- which(arrays[[3]][, , z], arr.ind = TRUE)
  stopifnot(nrow(xy) > 0L)
  xy <- xy[order(xy[, 1], xy[, 2]), , drop = FALSE]
  selected <- xy[which.min(rowSums(sweep(xy, 2, colMeans(xy))^2)), ]
  centre <- c(selected, z)
  for (view in c("Sagittal", "Axial")) {
    axes <- if (view == "Sagittal") c(2L, 3L) else c(1L, 2L)
    extent <- if (view == "Sagittal") c(72, 77) else c(53, 30)
    indices <- lapply(seq_along(axes), function(i) {
      axis <- axes[[i]]
      n <- dim(arrays[[1]])[[axis]]
      count <- min(n, round(extent[[i]] / spacing[[axis]]))
      first <- min(max(1, centre[[axis]] - count %/% 2L), n - count + 1L)
      seq.int(first, length.out = count)
    })
    crop <- function(x) {
      plane <- if (view == "Sagittal") x[centre[[1]], , ] else x[, , z]
      plane[indices[[1]], indices[[2]], drop = FALSE]
    }
    panels[[length(panels) + 1L]] <- list(
      subject = subject, view = view,
      image = crop(arrays[[1]]), cord = crop(arrays[[2]]), lesion = crop(arrays[[3]]),
      x = (indices[[1]] - 1) * spacing[axes[[1]]] + affine[axes[[1]], 4],
      y = (indices[[2]] - 1) * spacing[axes[[2]]] + affine[axes[[2]], 4],
      slice_axis = setdiff(1:3, axes), slice_index = centre[setdiff(1:3, axes)],
      window = unname(quantile(crop(arrays[[1]]), c(0.01, 0.99))),
      source_sha256 = as.list(reference[paste0(roles, "_sha256")])
    )
  }
}
example <- list(
  schema_version = 1L, coordinate_system = "RAS", units = "mm",
  source_doi = "10.17632/sjpx7md7cf.1", licence = "CC BY 4.0",
  model = "SCT 7.4 SCIsegV2 r20240729",
  selection = "Axial slice with most lesion voxels; sagittal slice through nearest lesion voxel to that slice's centroid.",
  panels = panels
)
output <- if (length(args) == 2L) args[[2]] else "inst/extdata/showcase/mri-slices.rds"
saveRDS(example, output, version = 2L, compress = "xz")
cat("Saved six native-resolution MRI crops to", output, "\n")
