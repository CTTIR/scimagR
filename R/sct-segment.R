#' Segment Spinal Cord
#'
#' Runs the contrast-agnostic spinal cord segmentation model of the Spinal
#' Cord Toolbox (Bédard et al. 2025) through `sct_deepseg`. The wrapper
#' uses the task syntax of the installed SCT version
#' (`sct_deepseg spinalcord` from SCT 7.0, `sct_deepseg -task
#' seg_sc_contrast_agnostic` before).
#'
#' @param input Character. Path to NIfTI file (.nii.gz).
#' @param output Character. Path for output segmentation. Auto-generated if
#'   `NULL`: `<input>_seg.nii.gz` in `output_dir`.
#' @param output_dir Character. Directory for output. Alternative to `output`.
#'   Defaults to the directory of `input`.
#' @param overwrite Logical. Re-run if output exists? Default `FALSE`
#'   (valid existing masks are reused; use [sci_process_images()] for
#'   content-aware checkpointing).
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @param qc_dir Character. If provided, `sct_deepseg` also writes its HTML
#'   QC report to this directory after validating the masks.
#' @return Character. Path to output segmentation file, or `NA` on failure
#'   (non-zero exit status, or no output file written).
#' @references Bédard S, Karthik EN, Tsagkas C, et al. (2025). Towards
#'   contrast-agnostic soft segmentation of the spinal cord. *Medical Image
#'   Analysis* 101:103473. \doi{10.1016/j.media.2025.103473}
#' @export
#' @examples
#' # An existing output is checked for readable voxels and matching geometry.
#' dir <- file.path(tempdir(), "sct-seg-example")
#' dir.create(dir, showWarnings = FALSE)
#' t2w <- file.path(dir, "sub-01_T2w.nii.gz")
#' image <- RNifti::asNifti(array(1, c(5, 6, 7)))
#' RNifti::pixunits(image) <- "mm"
#' RNifti::writeNifti(image, t2w)
#' RNifti::writeNifti(
#'   image,
#'   file.path(dir, "sub-01_T2w_seg.nii.gz")
#' )
#' sct_segment_sc(t2w)
#' unlink(dir, recursive = TRUE)
#'
#' \donttest{
#' # With SCT installed: segment the PAM50 T2w template shipped with SCT.
#' # This runs a deep-learning model and can take several minutes.
#' sct <- check_sct(verbose = FALSE)
#' if (sct$available && interactive()) {
#'   pam50_t2 <- file.path(
#'     dirname(dirname(sct$path)), "data", "PAM50",
#'     "template", "PAM50_t2.nii.gz"
#'   )
#'   if (file.exists(pam50_t2)) {
#'     sct_segment_sc(pam50_t2, output_dir = tempdir())
#'   }
#' }
#' }
sct_segment_sc <- function(input,
                           output = NULL,
                           output_dir = NULL,
                           overwrite = FALSE,
                           verbose = TRUE,
                           qc_dir = NULL) {
  rlang::check_required(input)
  sct_require_image(input)
  sct_check_flag(overwrite)
  sct_check_flag(verbose)
  if (!is.null(output_dir)) check_single_path(output_dir)
  if (!is.null(qc_dir)) check_single_path(qc_dir)
  if (is.null(output)) {
    output <- file.path(
      output_dir %||% dirname(input),
      paste0(nii_stem(basename(input)), "_seg.nii.gz")
    )
  }
  check_single_path(output)
  if (!nzchar(nii_ext(output))) cli::cli_abort("Output must be a NIfTI path.")
  sct_protect_inputs(output, input)
  if (!sct_recover_outputs(c(output, paste0(nii_stem(output), ".json")))) {
    return(NA_character_)
  }
  if (file.exists(output) && !overwrite) {
    if (!sct_validate_image(output, input, mask = TRUE)) {
      return(NA_character_)
    }
    if (!is.null(qc_dir) && sct_generate_qc(input, output, qc_dir,
      verbose = verbose
    ) != 0L) {
      return(NA_character_)
    }
    if (verbose) cli::cli_alert_info("Output exists, validated: {.path {output}}")
    return(output)
  }
  scratch <- sct_temp_dir()
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  staged <- file.path(scratch, basename(output))
  staged_input <- sct_stage_deepseg_input(input, scratch)
  args <- c(sct_deepseg_task_args("spinalcord"), "-i", staged_input, "-o", staged)
  # QC is generated separately from the validated final mask so report paths
  # never refer to a temporary output that disappears at function return.
  result <- sct_run("sct_deepseg", args = args, verbose = verbose)
  if (result$exit_code != 0L || !sct_output_exists(staged, "sct_deepseg") ||
    !sct_validate_image(staged, input, mask = TRUE)) {
    return(NA_character_)
  }
  files <- sct_with_sidecars(staged, output)
  if (is.null(files) || !do.call(sct_publish_files, files)) {
    return(NA_character_)
  }
  if (!is.null(qc_dir) && sct_generate_qc(input, output, qc_dir,
    verbose = verbose
  ) != 0L) {
    return(NA_character_)
  }
  if (verbose) cli::cli_alert_success("SC segmentation saved: {.path {output}}")
  output
}

#' Segment SCI Lesion
#'
#' Runs the SCIsegV2 lesion segmentation model (Karthik et al. 2025) through
#' `sct_deepseg` (`sct_deepseg lesion_sci_t2` from SCT 7.0, `sct_deepseg
#' -task seg_sc_lesion_t2w_sci` before). The model segments both the lesion
#' and the spinal cord: the lesion mask is written to `output`, the cord
#' mask next to it with the suffix `_sc_seg` (for the default output
#' `<input>_lesion_seg.nii.gz` this is `<input>_sc_seg.nii.gz`).
#'
#' @inheritParams sct_segment_sc
#' @param input Character. Path to T2w NIfTI file (.nii.gz).
#' @param output Character. Path for output lesion segmentation.
#'   Auto-generated if `NULL`: `<input>_lesion_seg.nii.gz` in `output_dir`.
#' @return Character. Path to output lesion segmentation, or `NA` on failure
#'   (non-zero exit status, no lesion mask written, or the mask could not be
#'   saved to `output`).
#' @references Karthik EN, Valošek J, Farner L, et al. (2025). SCIsegV2: A
#'   universal tool for segmentation of intramedullary lesions in spinal cord
#'   injury. In *Applications of Medical Artificial Intelligence* (AMAI 2024),
#'   Lecture Notes in Computer Science, pp. 198--209.
#'   \doi{10.1007/978-3-031-82007-6_19}
#' @export
#' @examples
#' # Both existing masks are checked before reuse; an empty lesion is valid.
#' dir <- file.path(tempdir(), "sct-lesion-example")
#' dir.create(dir, showWarnings = FALSE)
#' t2w <- file.path(dir, "sub-01_T2w.nii.gz")
#' image <- RNifti::asNifti(array(1, c(5, 6, 7)))
#' RNifti::pixunits(image) <- "mm"
#' RNifti::writeNifti(image, t2w)
#' empty <- image
#' empty[] <- 0
#' RNifti::writeNifti(
#'   empty,
#'   file.path(dir, "sub-01_T2w_lesion_seg.nii.gz")
#' )
#' RNifti::writeNifti(
#'   image,
#'   file.path(dir, "sub-01_T2w_sc_seg.nii.gz")
#' )
#' sct_segment_lesion(t2w)
#' unlink(dir, recursive = TRUE)
#'
#' \donttest{
#' # With SCT installed: run SCIsegV2 on your own T2-weighted image.
#' # This runs a deep-learning model and can take several minutes.
#' t2w <- "sub-01_T2w.nii.gz"
#' if (check_sct(verbose = FALSE)$available && file.exists(t2w)) {
#'   sct_segment_lesion(t2w, output_dir = tempdir())
#' }
#' }
sct_segment_lesion <- function(input,
                               output = NULL,
                               output_dir = NULL,
                               overwrite = FALSE,
                               verbose = TRUE,
                               qc_dir = NULL) {
  rlang::check_required(input)
  sct_require_image(input)
  sct_check_flag(overwrite)
  sct_check_flag(verbose)
  if (!is.null(output_dir)) check_single_path(output_dir)
  if (!is.null(qc_dir)) check_single_path(qc_dir)
  if (is.null(output)) {
    output <- file.path(
      output_dir %||% dirname(input),
      paste0(nii_stem(basename(input)), "_lesion_seg.nii.gz")
    )
  }
  check_single_path(output)
  ext <- nii_ext(output)
  if (!nzchar(ext)) cli::cli_abort("Output must be a NIfTI path.")
  sc_out <- paste0(sub("_lesion_seg$", "", nii_stem(output)), "_sc_seg", ext)
  sct_protect_inputs(c(output, sc_out), input)
  if (!sct_recover_outputs(c(
    output, sc_out,
    paste0(nii_stem(c(output, sc_out)), ".json")
  ))) {
    return(NA_character_)
  }
  if ((file.exists(output) || file.exists(sc_out)) && !overwrite) {
    valid <- sct_validate_image(output, input, mask = TRUE, allow_empty = TRUE) &&
      sct_validate_image(sc_out, input, mask = TRUE)
    if (!valid) {
      return(NA_character_)
    }
    if (!is.null(qc_dir) && sct_generate_qc(input, sc_out, qc_dir,
      process = "sct_deepseg_lesion", lesion = output, verbose = verbose
    ) != 0L) {
      return(NA_character_)
    }
    if (verbose) cli::cli_alert_info("Output exists, validated: {.path {output}}")
    return(output)
  }
  scratch <- sct_temp_dir()
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  stem <- file.path(scratch, nii_stem(basename(input)))
  staged_input <- sct_stage_deepseg_input(input, scratch)
  args <- c(
    sct_deepseg_task_args("lesion_sci_t2"), "-i", staged_input,
    "-o", paste0(stem, ext)
  )
  result <- sct_run("sct_deepseg", args = args, verbose = verbose)
  lesion_tmp <- paste0(stem, "_lesion_seg", ext)
  sc_tmp <- paste0(stem, "_sc_seg", ext)
  if (result$exit_code != 0L ||
    !sct_output_exists(lesion_tmp, "sct_deepseg") ||
    !sct_output_exists(sc_tmp, "sct_deepseg") ||
    !sct_validate_image(lesion_tmp, input, mask = TRUE, allow_empty = TRUE) ||
    !sct_validate_image(sc_tmp, input, mask = TRUE)) {
    return(NA_character_)
  }
  files <- sct_with_sidecars(c(lesion_tmp, sc_tmp), c(output, sc_out))
  if (is.null(files) || !do.call(sct_publish_files, files)) {
    return(NA_character_)
  }
  if (!is.null(qc_dir) && sct_generate_qc(input, sc_out, qc_dir,
    process = "sct_deepseg_lesion", lesion = output, verbose = verbose
  ) != 0L) {
    return(NA_character_)
  }
  if (verbose) cli::cli_alert_success("Lesion segmentation saved: {.path {output}}")
  output
}

# Copy a file SCT wrote to its final path; warn and return FALSE when the
# copy fails (e.g. the target folder cannot be created or written).
copy_sct_output <- function(from, to, what) {
  ok <- suppressWarnings(file.copy(from, to, overwrite = TRUE))
  if (!isTRUE(ok)) {
    cli::cli_warn(c(
      "Could not save the {what} to {.path {to}}.",
      "i" = "Check that its folder exists and is writable."
    ))
  }
  isTRUE(ok)
}

# Abort unless `x` is a single character string (a file path).
check_single_path <- function(x, arg = rlang::caller_arg(x),
                              call = rlang::caller_env()) {
  if (!is.character(x) || length(x) != 1L || is.na(x) || !nzchar(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be a single file path (a character string).",
      class = "scimagR_error_input",
      call = call
    )
  }
  invisible(TRUE)
}
