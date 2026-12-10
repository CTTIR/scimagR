#' Extract Lesion Parameters
#'
#' Runs `sct_analyze_lesion` to compute lesion volume, length, maximum axial
#' damage ratio and tissue bridge measurements. SCT writes the results to a
#' spreadsheet named after the lesion mask: `<lesion_seg>_analysis.xlsx`
#' (SCT 6.5 and later) or `<lesion_seg>_analysis.xls` (SCT 6.4).
#'
#' @param lesion_seg Character. Path to lesion segmentation NIfTI.
#' @param sc_seg Character. Path to spinal cord segmentation NIfTI.
#' @param output_dir Character. Directory for the output files. Defaults to
#'   the directory of `lesion_seg`.
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @return Character. Path to the analysis spreadsheet written by SCT, or
#'   `NA` on failure (non-zero exit status, or no spreadsheet written).
#' @export
#' @examples
#' # Inputs are checked before SCT is called:
#' try(sct_analyze_lesion("missing_lesion_seg.nii.gz", "missing_seg.nii.gz"))
#'
#' \donttest{
#' # With SCT installed: analyse your own lesion and cord masks, for example
#' # those written by sct_segment_lesion().
#' lesion <- "sub-01_T2w_lesion_seg.nii.gz"
#' cord <- "sub-01_T2w_sc_seg.nii.gz"
#' if (check_sct(verbose = FALSE)$available &&
#'   file.exists(lesion) && file.exists(cord)) {
#'   sct_analyze_lesion(lesion, cord, output_dir = tempdir())
#' }
#' }
sct_analyze_lesion <- function(lesion_seg,
                               sc_seg,
                               output_dir = NULL,
                               verbose = TRUE) {
  rlang::check_required(lesion_seg)
  rlang::check_required(sc_seg)
  sct_require_image(lesion_seg, "Lesion segmentation", mask = TRUE, allow_empty = TRUE)
  sct_require_image(sc_seg, "SC segmentation", lesion_seg, mask = TRUE)
  sct_check_flag(verbose)
  dir_out <- output_dir %||% dirname(lesion_seg)
  check_single_path(dir_out)
  scratch <- sct_temp_dir()
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  staged_lesion <- sct_stage_input(lesion_seg, file.path(scratch, "lesion-input"))
  staged_cord <- sct_stage_input(sc_seg, file.path(scratch, "cord-input"))
  args <- c("-m", staged_lesion, "-s", staged_cord, "-ofolder", scratch)
  result <- sct_run("sct_analyze_lesion", args, verbose = verbose)
  if (result$exit_code != 0L) {
    return(NA_character_)
  }
  base <- file.path(scratch, paste0(nii_stem(basename(lesion_seg)), "_analysis"))
  candidates <- paste0(base, c(".xlsx", ".xls"))
  found <- candidates[vapply(candidates, sct_nonempty_file, logical(1))]
  if (!length(found)) {
    sct_output_exists(candidates[[1L]], "sct_analyze_lesion")
    return(NA_character_)
  }
  output <- found[[1L]]
  empty_lesion <- !any(as.numeric(RNifti::readNifti(lesion_seg)) > 0)
  readable <- sct_valid_lesion_table(output, allow_empty = empty_lesion)
  if (!readable) {
    cli::cli_warn("SCT did not write a readable analysis spreadsheet.")
    return(NA_character_)
  }
  files <- list.files(scratch, full.names = TRUE)
  files <- files[!dir.exists(files)]
  destinations <- file.path(dir_out, basename(files))
  sct_protect_inputs(destinations, c(lesion_seg, sc_seg))
  if (!sct_publish_files(files, destinations)) {
    return(NA_character_)
  }
  output <- file.path(dir_out, basename(output))
  if (verbose) cli::cli_alert_success("Lesion analysis saved: {.path {output}}")
  output
}

#' Extract Morphometric Parameters
#'
#' Runs `sct_process_segmentation` to compute cross-sectional area (CSA),
#' AP diameter, transverse diameter and other shape metrics of the spinal
#' cord. By default SCT averages the metrics over all slices of the
#' segmentation and leaves the `VertLevel` column of the CSV empty. Use
#' `vert` to restrict the average to vertebral levels (`VertLevel` then
#' lists them), `perlevel = TRUE` to get one row per level, or
#' `perslice = TRUE` to get one row per slice with its vertebral level.
#'
#' @param sc_seg Character. Path to spinal cord segmentation NIfTI.
#' @param vert_labels Character. Path to the vertebral level file, i.e. the
#'   labelled segmentation returned by [sct_label_vertebrae()]. Default
#'   `NULL` for whole-cord or per-slice metrics without level assignment.
#' @param output_dir Character. Directory for CSV output. Defaults to the
#'   directory of `sc_seg`.
#' @param perslice Logical. Compute per-slice metrics. Default `FALSE`.
#' @param vert Vertebral levels to aggregate over, as a numeric vector
#'   (e.g. `2:7` for C2 to C7) or a character string in SCT syntax
#'   (e.g. `"2:7"`). Default `NULL` (all slices).
#' @param perlevel Logical. One row per vertebral level in `vert`. Needs
#'   `vert`. Default `FALSE`.
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @return Character. Path to output CSV (`<sc_seg>_csa.csv`), or `NA` on
#'   failure (non-zero exit status, or no CSV written).
#' @export
#' @examples
#' # Inputs are checked before SCT is called:
#' try(sct_process_segmentation(
#'   "missing_seg.nii.gz",
#'   "missing_seg_labeled.nii.gz"
#' ))
#'
#' \donttest{
#' # With SCT installed: CSA per vertebral level of the PAM50 template cord.
#' sct <- check_sct(verbose = FALSE)
#' if (sct$available) {
#'   pam50 <- file.path(
#'     dirname(dirname(sct$path)), "data", "PAM50",
#'     "template"
#'   )
#'   cord <- file.path(pam50, "PAM50_cord.nii.gz")
#'   levels <- file.path(pam50, "PAM50_levels.nii.gz")
#'   if (file.exists(cord) && file.exists(levels)) {
#'     csv <- sct_process_segmentation(cord, levels,
#'       output_dir = tempdir(),
#'       vert = 2:4, perlevel = TRUE
#'     )
#'     if (!is.na(csv)) utils::read.csv(csv, check.names = FALSE)
#'   }
#' }
#' }
sct_process_segmentation <- function(sc_seg,
                                     vert_labels = NULL,
                                     output_dir = NULL,
                                     perslice = FALSE,
                                     verbose = TRUE,
                                     vert = NULL,
                                     perlevel = FALSE) {
  rlang::check_required(sc_seg)
  sct_require_image(sc_seg, "SC segmentation", mask = TRUE)
  sct_check_flag(perslice)
  sct_check_flag(perlevel)
  sct_check_flag(verbose)
  if (!is.null(vert_labels)) {
    sct_require_image(vert_labels, "Vertebral labels", sc_seg)
    if (!sct_valid_labels(vert_labels, sc_seg)) {
      return(NA_character_)
    }
  } else if (!is.null(vert) || perlevel) {
    cli::cli_abort("Vertebral labels are required for level-specific metrics.",
      class = "scimagR_error_input"
    )
  }
  if (perlevel && is.null(vert)) {
    cli::cli_abort("perlevel = TRUE needs the vertebral levels in vert.",
      class = "scimagR_error_input"
    )
  }
  dir_out <- output_dir %||% dirname(sc_seg)
  check_single_path(dir_out)
  output_csv <- file.path(dir_out, paste0(nii_stem(basename(sc_seg)), "_csa.csv"))
  scratch <- sct_temp_dir()
  on.exit(unlink(scratch, recursive = TRUE), add = TRUE)
  staged <- file.path(scratch, basename(output_csv))
  args <- c("-i", sc_seg, "-o", staged)
  if (!is.null(vert_labels)) args <- c(args, "-vertfile", vert_labels)
  if (!is.null(vert)) args <- c(args, "-vert", format_vert_levels(vert))
  if (perlevel) args <- c(args, "-perlevel", "1")
  if (perslice) args <- c(args, "-perslice", "1")
  result <- sct_run("sct_process_segmentation", args, verbose = verbose)
  if (result$exit_code != 0L || !sct_output_exists(staged, "sct_process_segmentation")) {
    return(NA_character_)
  }
  metrics <- tryCatch(utils::read.csv(staged, check.names = FALSE), error = function(e) NULL)
  if (is.null(metrics) || !nrow(metrics) || !("MEAN(area)" %in% names(metrics)) ||
    !is.numeric(metrics[["MEAN(area)"]]) ||
    any(!is.finite(metrics[["MEAN(area)"]])) || any(metrics[["MEAN(area)"]] <= 0)) {
    cli::cli_warn("SCT did not write a valid CSA table with finite positive areas.")
    return(NA_character_)
  }
  if (!sct_publish_files(staged, output_csv)) {
    return(NA_character_)
  }
  if (verbose) cli::cli_alert_success("CSA metrics saved: {.path {output_csv}}")
  output_csv
}

# Format vertebral levels for SCT's `-vert`: a run of consecutive integers
# becomes "a:b", other integer vectors "a,b,c"; strings pass through.
format_vert_levels <- function(vert, call = rlang::caller_env()) {
  valid <- TRUE
  if (is.character(vert)) {
    valid <- length(vert) == 1L && !is.na(vert) &&
      grepl("^[0-9]+(:[0-9]+)?(,[0-9]+(:[0-9]+)?)*$", vert)
    if (valid) {
      groups <- strsplit(vert, ",", fixed = TRUE)[[1L]]
      parsed <- lapply(groups, function(g) as.numeric(strsplit(g, ":", fixed = TRUE)[[1L]]))
      valid <- all(vapply(parsed, function(x) {
        all(is.finite(x) & x >= 1 & x <= 30) &&
          (length(x) == 1L || x[[1L]] <= x[[2L]])
      }, logical(1)))
    }
  } else {
    valid <- is.numeric(vert) && length(vert) > 0L && !anyNA(vert) &&
      all(is.finite(vert) & vert == round(vert) & vert >= 1 & vert <= 30) &&
      !anyDuplicated(vert)
  }
  if (!isTRUE(valid)) {
    cli::cli_abort("vert must contain whole levels from 1 to 30 or ascending ranges such as '2:7'.",
      class = "scimagR_error_input", call = call
    )
  }
  if (is.character(vert)) {
    return(vert)
  }
  vert <- as.integer(vert)
  if (length(vert) > 1L && all(diff(vert) == 1L)) {
    return(paste0(vert[[1L]], ":", vert[[length(vert)]]))
  }
  paste(vert, collapse = ",")
}
