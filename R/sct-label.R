#' Label Vertebral Levels
#'
#' Runs SCT's `sct_label_vertebrae` on a spinal cord segmentation. SCT
#' writes two files into `output_dir`, both named after the segmentation:
#' `<segmentation>_labeled.nii.gz` (the cord segmentation with each voxel
#' set to its vertebral level) and `<segmentation>_labeled_discs.nii.gz`
#' (one label per intervertebral disc). The first is returned, because it
#' is the vertebral level file that [sct_process_segmentation()] expects.
#'
#' @param input Character. Path to T2w NIfTI file.
#' @param segmentation Character. Path to spinal cord segmentation.
#' @param contrast Character. MRI contrast type, `"t2"` (cord dark, CSF
#'   bright) or `"t1"`. Default `"t2"`.
#' @param output_dir Character. Directory for output labels. Defaults to
#'   the directory of `input`.
#' @param overwrite Logical. Re-run if output exists? Default `FALSE`.
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @param initcenter Integer. Known vertebral level at the centre slice.
#' @param initz Numeric length two. Zero-based superior-inferior slice index
#'   and its vertebral level in SCT's RPI orientation.
#' @param initlabel Character. NIfTI containing an initialization disc label.
#' @param discfile Character. Manual disc-label NIfTI for all levels.
#'   The four initialization controls are mutually exclusive.
#' @return Character. Path to the labelled segmentation
#'   (`<segmentation>_labeled.nii.gz`), or `NA` on failure (non-zero exit
#'   status, or no output file written).
#' @export
#' @examples
#' # Existing labelled masks must be readable and match the input geometry.
#' dir <- file.path(tempdir(), "sct-label-example")
#' dir.create(dir, showWarnings = FALSE)
#' t2w <- file.path(dir, "sub-01_T2w.nii.gz")
#' seg <- file.path(dir, "sub-01_T2w_seg.nii.gz")
#' image <- RNifti::asNifti(array(1, c(5, 6, 7)))
#' RNifti::pixunits(image) <- "mm"
#' for (f in c(t2w, seg, file.path(
#'   dir,
#'   c("sub-01_T2w_seg_labeled.nii.gz", "sub-01_T2w_seg_labeled_discs.nii.gz")
#' ))) {
#'   RNifti::writeNifti(image, f)
#' }
#' sct_label_vertebrae(t2w, seg)
#' unlink(dir, recursive = TRUE)
#'
#' \donttest{
#' # With SCT installed: label the PAM50 template (takes about a minute).
#' sct <- check_sct(verbose = FALSE)
#' if (sct$available && interactive()) {
#'   pam50 <- file.path(
#'     dirname(dirname(sct$path)), "data", "PAM50",
#'     "template"
#'   )
#'   t2w <- file.path(pam50, "PAM50_t2.nii.gz")
#'   seg <- file.path(pam50, "PAM50_cord.nii.gz")
#'   if (file.exists(t2w) && file.exists(seg)) {
#'     sct_label_vertebrae(t2w, seg, output_dir = tempdir())
#'   }
#' }
#' }
sct_label_vertebrae <- function(input,
                                segmentation,
                                contrast = "t2",
                                output_dir = NULL,
                                overwrite = FALSE,
                                verbose = TRUE,
                                initcenter = NULL,
                                initz = NULL,
                                initlabel = NULL,
                                discfile = NULL) {
  rlang::check_required(input)
  rlang::check_required(segmentation)
  sct_require_image(input)
  sct_require_image(segmentation, "Segmentation file", input, mask = TRUE)
  sct_check_flag(overwrite)
  sct_check_flag(verbose)
  if (!is.character(contrast) || length(contrast) != 1L ||
    is.na(contrast) || !contrast %in% c("t2", "t1")) {
    cli::cli_abort("contrast must be 't2' or 't1'.", class = "scimagR_error_input")
  }
  controls <- list(initcenter, initz, initlabel, discfile)
  if (sum(!vapply(controls, is.null, logical(1))) > 1L) {
    cli::cli_abort("Use only one mutually exclusive labelling initialization control.")
  }
  extra <- character()
  if (!is.null(initcenter)) {
    if (!is.numeric(initcenter) || length(initcenter) != 1L ||
      !is.finite(initcenter) || initcenter != round(initcenter) || initcenter < 1 || initcenter > 30) {
      cli::cli_abort("initcenter must be a whole vertebral level between 1 and 30.")
    }
    extra <- c("-initcenter", as.character(initcenter))
  }
  if (!is.null(initz)) {
    if (!is.numeric(initz) || length(initz) != 2L || any(!is.finite(initz)) ||
      any(initz != round(initz)) || initz[[1L]] < 0 || initz[[2L]] < 1 || initz[[2L]] > 30) {
      cli::cli_abort("initz must contain a nonnegative slice index and a vertebral level from 1 to 30.")
    }
    extra <- c("-initz", paste(initz, collapse = ","))
  }
  for (flag in c("initlabel", "discfile")) {
    value <- get(flag)
    if (!is.null(value)) {
      sct_require_image(value, "Label image", input)
      if (!sct_valid_labels(value, input, warn = FALSE)) cli::cli_abort("Invalid label image.")
      extra <- c(paste0("-", flag), value)
    }
  }
  dir_out <- output_dir %||% dirname(input)
  check_single_path(dir_out)
  outputs <- file.path(dir_out, paste0(
    nii_stem(basename(segmentation)),
    c("_labeled", "_labeled_discs"), nii_ext(segmentation)
  ))
  sct_protect_inputs(outputs, c(input, segmentation, initlabel, discfile))
  if (!sct_recover_outputs(outputs)) {
    return(NA_character_)
  }
  if (any(file.exists(outputs)) && !overwrite) {
    if (!all(vapply(outputs, sct_valid_labels, logical(1), reference = input))) {
      return(NA_character_)
    }
    if (verbose) cli::cli_alert_info("Output exists, validated: {.path {outputs[[1L]]}}")
    return(outputs[[1L]])
  }
  scratch <- sct_temp_dir()
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  args <- c(
    "-i", input, "-s", segmentation, "-c", contrast,
    "-ofolder", scratch, extra
  )
  result <- sct_run("sct_label_vertebrae", args, verbose = verbose)
  staged <- file.path(scratch, basename(outputs))
  if (result$exit_code != 0L) {
    return(NA_character_)
  }
  for (path in staged) {
    if (!sct_output_exists(path, "sct_label_vertebrae") ||
      !sct_valid_labels(path, reference = input)) {
      return(NA_character_)
    }
  }
  if (!sct_publish_files(staged, outputs)) {
    return(NA_character_)
  }
  if (verbose) cli::cli_alert_success("Vertebral labels saved: {.path {outputs[[1L]]}}")
  outputs[[1L]]
}
