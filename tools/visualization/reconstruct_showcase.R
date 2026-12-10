# Reconstruct the fixed public example with the package's physical-coordinate API.
# Usage: Rscript tools/visualization/reconstruct_showcase.R cord.nii.gz lesion.nii.gz [output-directory]
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2L || length(args) > 3L) {
  stop("Provide the subject 15 paired cord and lesion masks, then an optional output directory.")
}
library(scimagR)
root <- normalizePath(".", mustWork = TRUE)
sources <- readr::read_csv(file.path(root, "inst/extdata/showcase/mri-sources.csv"),
  col_types = readr::cols(.default = "c"), show_col_types = FALSE
)
source <- sources[sources$subject == "15", ]
stopifnot(nrow(source) == 1L)
observed <- vapply(args[1:2], digest::digest, character(1), algo = "sha256", file = TRUE)
stopifnot(unname(observed) == c(source$cord_sha256, source$lesion_sha256))
cord <- sci_reconstruct_surface(args[[1]])
lesion <- sci_reconstruct_surface(args[[2]])
example <- list(
  schema_version = 1L, subject = "15", coordinate_system = "RAS", units = "mm",
  model = "SCT 7.4 SCIsegV2 r20240729", source_doi = "10.17632/sjpx7md7cf.1",
  licence = "CC BY 4.0", source_sha256 = list(cord = observed[[1]], lesion = observed[[2]]),
  reconstruction = "misc3d marching cubes at 0.5; exterior zero padding; no smoothing or decimation",
  misc3d_version = as.character(utils::packageVersion("misc3d")),
  cord = cord, lesion = lesion
)
output <- if (length(args) == 3L) args[[3]] else file.path(root, "inst/extdata/showcase")
dir.create(output, recursive = TRUE, showWarnings = FALSE)
saveRDS(example, file.path(output, "spinal-surfaces.rds"), version = 2L, compress = "xz")
serial <- example
serial$cord <- unclass(cord)
serial$lesion <- unclass(lesion)
jsonlite::write_json(serial, file.path(output, "spinal-surfaces.json"),
  auto_unbox = TRUE, matrix = "rowmajor", digits = NA
)
cat("Cord:", nrow(cord$vertices), "vertices,", nrow(cord$faces), "faces\n")
cat("Lesion:", nrow(lesion$vertices), "vertices,", nrow(lesion$faces), "faces\n")
