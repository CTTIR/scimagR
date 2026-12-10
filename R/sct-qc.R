#' Generate SCT Quality Control Report
#'
#' Creates an HTML QC report with `sct_qc`, overlaying a segmentation on the
#' original image.
#'
#' For a lesion report (`process = "sct_deepseg_lesion"`), `segmentation`
#' is the spinal cord mask and `lesion` the lesion mask; `sct_qc` then also
#' needs the `plane` of the report.
#'
#' @param input Character. Path to original NIfTI image.
#' @param segmentation Character. Path to segmentation overlay (the spinal
#'   cord mask for a lesion report).
#' @param qc_dir Character. Directory for QC HTML output.
#' @param process Character. The `sct_qc -p` process the report is made
#'   for, e.g. `"sct_deepseg_sc"` (default), `"sct_deepseg_lesion"` or
#'   `"sct_label_vertebrae"`. The former default `"sct_deepseg"`, which
#'   `sct_qc` does not accept, is treated as `"sct_deepseg_sc"`.
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @param lesion Character. Path to the lesion mask. Required when
#'   `process = "sct_deepseg_lesion"`, ignored otherwise. Default `NULL`.
#' @param plane Character. `"sagittal"` (default) or `"axial"`; the plane of
#'   a lesion report.
#' @return Exit code (invisible).
#' @export
#' @examples
#' # Inputs are checked before SCT is called:
#' try(sct_generate_qc(
#'   "missing_T2w.nii.gz", "missing_seg.nii.gz",
#'   file.path(tempdir(), "qc")
#' ))
#'
#' \donttest{
#' # With SCT installed: QC report of the PAM50 template cord mask.
#' sct <- check_sct(verbose = FALSE)
#' if (sct$available) {
#'   pam50 <- file.path(
#'     dirname(dirname(sct$path)), "data", "PAM50",
#'     "template"
#'   )
#'   t2w <- file.path(pam50, "PAM50_t2.nii.gz")
#'   seg <- file.path(pam50, "PAM50_cord.nii.gz")
#'   if (file.exists(t2w) && file.exists(seg)) {
#'     sct_generate_qc(t2w, seg, qc_dir = file.path(tempdir(), "qc"))
#'   }
#' }
#' }
sct_generate_qc <- function(input,
                            segmentation,
                            qc_dir,
                            process = "sct_deepseg_sc",
                            verbose = TRUE,
                            lesion = NULL,
                            plane = c("sagittal", "axial")) {
  rlang::check_required(input)
  rlang::check_required(segmentation)
  rlang::check_required(qc_dir)
  plane <- rlang::arg_match(plane)
  sct_require_image(input)
  sct_require_image(segmentation, "Segmentation file", input)
  check_single_path(qc_dir)
  check_single_path(process)
  sct_check_flag(verbose)
  if (identical(process, "sct_deepseg")) process <- "sct_deepseg_sc"
  lesion_args <- character()
  if (identical(process, "sct_deepseg_lesion")) {
    if (is.null(lesion)) {
      cli::cli_abort("A lesion QC report needs the lesion mask in lesion.",
        class = "scimagR_error_input"
      )
    }
    sct_require_image(lesion, "Lesion file", input, mask = TRUE, allow_empty = TRUE)
    lesion_args <- c("-d", lesion, "-plane", plane)
  }
  scratch <- sct_temp_dir()
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  # Copy existing entries into the staging report so cumulative QC and review
  # annotations survive; only a newly written entry can establish success.
  if (dir.exists(qc_dir)) {
    markers <- list.dirs(qc_dir, recursive = TRUE, full.names = TRUE)
    markers <- markers[grepl("\\.scimagR-transaction$", markers)]
    if (!sct_recover_outputs(sub("\\.scimagR-transaction$", "", markers))) {
      return(invisible(1L))
    }
    old <- list.files(qc_dir, recursive = TRUE, all.files = TRUE, no.. = TRUE)
    old <- old[!dir.exists(file.path(qc_dir, old))]
    for (f in old) {
      dir.create(dirname(file.path(scratch, f)), recursive = TRUE, showWarnings = FALSE)
      if (!file.copy(file.path(qc_dir, f), file.path(scratch, f), overwrite = TRUE)) {
        cli::cli_warn("Could not stage existing QC report.")
        return(invisible(1L))
      }
    }
  }
  json_dir <- file.path(scratch, "_json")
  old_entries <- list.files(json_dir, pattern = "\\.json$", full.names = TRUE)
  old_hashes <- tools::md5sum(old_entries)
  args <- c(
    "-i", input, "-s", segmentation, lesion_args,
    "-p", process, "-qc", scratch
  )
  result <- sct_run("sct_qc", args, verbose = verbose)
  if (result$exit_code != 0L) {
    return(invisible(result$exit_code))
  }
  entries <- list.files(json_dir, pattern = "\\.json$", full.names = TRUE)
  hashes <- tools::md5sum(entries)
  changed <- length(setdiff(entries, old_entries)) > 0L ||
    any(hashes[intersect(entries, old_entries)] != old_hashes[intersect(entries, old_entries)])
  if (!changed || !sct_qc_valid(scratch)) {
    cli::cli_warn("SCT finished but did not write a valid QC report.")
    return(invisible(1L))
  }
  files <- list.files(scratch,
    recursive = TRUE, full.names = FALSE,
    all.files = TRUE, no.. = TRUE
  )
  files <- files[!dir.exists(file.path(scratch, files))]
  sct_protect_inputs(file.path(qc_dir, files), c(input, segmentation, lesion))
  if (!sct_publish_files(file.path(scratch, files), file.path(qc_dir, files))) {
    return(invisible(1L))
  }
  if (verbose) cli::cli_alert_success("QC report generated in {.path {qc_dir}}")
  invisible(0L)
}
