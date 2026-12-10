# Usage: Rscript run_dicom_roundtrip.R dicom-series output-directory source-directory
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 3L)
pkgload::load_all(args[[3]], quiet = TRUE)
source <- normalizePath(args[[1]], mustWork = TRUE)
out <- args[[2]]
dir.create(out, recursive = TRUE, showWarnings = FALSE)
originals <- list.files(source, full.names = TRUE)
originals <- originals[!dir.exists(originals)]
before <- vapply(originals, digest::digest, character(1), file = TRUE, algo = "sha256")
layout <- file.path(out, "source-layout")
session <- file.path(layout, "CT001", "ses-01")
dir.create(session, recursive = TRUE, showWarnings = FALSE)
stopifnot(all(file.copy(originals, session, overwrite = FALSE, copy.mode = FALSE)))
metadata <- extract_dicom_metadata(layout, file.path(out, "metadata.csv"), per_series = TRUE)
stopifnot(nrow(readr::read_csv(metadata, show_col_types = FALSE)) == 1L)
converted <- convert_dcm2niix(session, file.path(out, "converted"))
mapping <- file.path(out, "mapping.csv")
anon <- file.path(out, "anonymized")
anonymize_dicom(layout, mapping, prefix = "CTTEST", output_dir = anon)
anon_session <- file.path(anon, "CT001", "ses-01")
anonymized <- convert_dcm2niix(anon_session, file.path(out, "converted-anonymized"))
stopifnot(length(converted) > 0L, length(converted) == length(anonymized))
image_summary <- function(path) {
  image <- RNifti::readNifti(path)
  list(
    path = path, dimensions = dim(image), voxel_sizes = as.numeric(RNifti::pixdim(image)),
    content_signature = digest::digest(list(
      dim(image), unname(RNifti::xform(image)),
      as.numeric(image)
    ), algo = "sha256")
  )
}
original_images <- lapply(converted, image_summary)
anonymized_images <- lapply(anonymized, image_summary)
stopifnot(identical(
  sort(vapply(original_images, `[[`, character(1), "content_signature")),
  sort(vapply(anonymized_images, `[[`, character(1), "content_signature"))
))
after <- vapply(originals, digest::digest, character(1), file = TRUE, algo = "sha256")
stopifnot(identical(before, after))
anon_receipt <- jsonlite::read_json(paste0(mapping, ".receipt.json"))
result <- list(
  source_files = length(originals), dicom_files = length(anon_receipt$files),
  raw_hashes_unchanged = TRUE, nifti_volumes = length(converted),
  original_images = original_images, anonymized_images = anonymized_images,
  voxel_values_equal_after_anonymization = TRUE,
  conversion = converted, anonymized_conversion = anonymized,
  dcm2niix = check_dcm2niix(FALSE), pydicom = check_pydicom(verbose = FALSE)
)
jsonlite::write_json(result, file.path(out, "roundtrip-result.json"), pretty = TRUE, auto_unbox = TRUE)
print(result)
